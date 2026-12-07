"""Resume a versioned audio batch. Codex supplies ElevenLabs and Studio MCP receipts."""
import argparse
from contextlib import contextmanager
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import sys
import tempfile

import requests

from check_roblox_audio_moderation import check_moderation
from setup_sounds_in_studio import SFX_CATEGORIES
from upload_roblox_audio import (
    UploadNotStarted, UploadOperationFailed, check_upload, load_manifest, start_upload,
)

NAME = re.compile(r'[A-Za-z][A-Za-z0-9_-]*')
ASSET = re.compile(r'[1-9][0-9]*')
OPERATION = re.compile(r'assets/v1/operations/[A-Za-z0-9_-]+')
CLOUD = {'upload', 'check_upload', 'check_review'}


def atomic_write(path, content):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as stream:
        temporary = Path(stream.name)
        try:
            stream.write(content)
            stream.flush()
            os.fsync(stream.fileno())
        except BaseException:
            stream.close()
            temporary.unlink()
            raise
    try:
        temporary.replace(path)
    finally:
        temporary.unlink(missing_ok=True)


def write_json(path, data):
    atomic_write(path, (json.dumps(data, ensure_ascii=False, indent=2) + '\n').encode())


@contextmanager
def locked(path):
    # Keep the lock file in place. The OS releases the lock if the process exits.
    with path.with_suffix(path.suffix + '.lock').open('a+b') as stream:
        stream.seek(0)
        if os.name == 'nt':
            import msvcrt
            msvcrt.locking(stream.fileno(), msvcrt.LK_LOCK, 1)
        else:
            import fcntl
            fcntl.flock(stream, fcntl.LOCK_EX)
        yield


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


class AudioBatch:
    def __init__(self, path, root):
        self.root = Path(root).resolve()
        self.path = self.safe_path(path)

    def safe_path(self, path):
        path = (self.root / path).resolve()
        if not path.is_relative_to(self.root):
            raise ValueError('Path is outside the audio workspace')
        return path

    def load(self):
        batch = json.loads(self.path.read_text(encoding='utf-8'))
        if batch.get('version', 1) != 1 or type(batch.get('placeId')) is not int or batch['placeId'] <= 0:
            raise ValueError('Unsupported batch version or invalid placeId')
        local_sources = batch.get('source') == 'commercial_sfx'
        if not local_sources and (not isinstance(batch.get('flowId'), str) or not batch['flowId']):
            raise ValueError('Missing flowId')
        names = [item['name'] for item in batch['items']]
        if len(set(names)) != len(names) or any(not NAME.fullmatch(name) for name in names):
            raise ValueError('Invalid or duplicate sound names')
        for item in batch['items']:
            if not local_sources and not item.get('nodeId'):
                raise ValueError('Missing ElevenLabs node ID: ' + item['name'])
            # The original Windows snapshot can contain workspace-relative backslashes.
            if 'file' in item:
                item['file'] = item['file'].replace('\\', '/')
        return batch

    def save(self, batch):
        batch['version'] = 1
        write_json(self.path, batch)

    def item(self, batch, name):
        for item in batch['items']:
            if item['name'] == name:
                return item
        raise ValueError('Unknown audio item: ' + name)

    @staticmethod
    def action(batch, item):
        state = item['state']
        if state == 'not_started':
            return 'generate'
        if state == 'generation_unknown':
            return 'reconcile_generation'
        if state == 'generating':
            return 'check_generation'
        if state == 'generated':
            return 'download'
        if state == 'generation_failed':
            return 'generation_failed'
        if state != 'candidate':
            raise ValueError('Invalid generation state: ' + state)
        if not item.get('selectedSha256') and not item.get('selected'):
            return 'select'
        if not batch.get('deployment'):
            return 'authorize_deployment'
        if item.get('finalized'):
            return 'complete'
        if item.get('studioVerified'):
            return 'finalize'
        if item.get('review', {}).get('status') == 'rejected':
            return 'review_rejected'
        if item.get('review', {}).get('status') == 'approved':
            if 'studioBaseline' not in item:
                return 'read_studio'
            return 'verify_studio' if item.get('studioRequested') else 'apply_studio'
        if item.get('assetId'):
            return 'check_review'
        if item.get('uploadFailed'):
            return 'upload_failed'
        if item.get('uploadOperation'):
            return 'check_upload'
        return 'reconcile_upload' if item.get('uploadUnknown') else 'upload'

    def status(self):
        batch = self.load()
        return [
            {**{key: item[key] for key in
                ('name', 'nodeId', 'sessionId', 'generationId', 'uploadOperation', 'assetId', 'lastError')
                if key in item},
             'action': self.action(batch, item)}
            for item in batch['items']
        ]

    def configure(self, creator_type, creator_id, prefix, sounds_dir, manifest):
        if creator_type not in ('group', 'user') or not ASSET.fullmatch(str(creator_id)):
            raise ValueError('Invalid deployment creator')
        config = {'creatorType': creator_type, 'creatorId': str(creator_id), 'prefix': prefix,
                  'soundsDir': self.safe_path(sounds_dir).relative_to(self.root).as_posix(),
                  'manifest': self.safe_path(manifest).relative_to(self.root).as_posix()}
        with locked(self.path):
            batch = self.load()
            if batch.get('deployment', config) != config:
                raise ValueError('Deployment is already bound to another target')
            load_manifest(self.safe_path(config['manifest']), creator_type, creator_id)
            batch['deployment'] = config
            self.save(batch)

    def claim_generation(self, names):
        if not names or len(names) > 20 or len(set(names)) != len(names):
            raise ValueError('Claim 1 to 20 unique items')
        with locked(self.path):
            batch = self.load()
            items = [self.item(batch, name) for name in names]
            if any(self.action(batch, item) != 'generate' for item in items):
                raise ValueError('Generation was already claimed for at least one item')
            for item in items:
                item['state'] = 'generation_unknown'
                item.pop('lastError', None)
            self.save(batch)
            return {'flowId': batch['flowId'], 'nodeIds': [item['nodeId'] for item in items]}

    def checked_candidate(self, item, expected):
        path = self.safe_path(item['file'])
        if not path.is_file() or sha256(path) != expected:
            raise ValueError('Candidate file missing or hash mismatch: ' + item['name'])
        return path

    def record(self, name, event, facts):
        if event == 'generation_submit':
            self.claim_generation([name])
            return
        with locked(self.path):
            batch = self.load()
            item = self.item(batch, name)
            action = self.action(batch, item)
            if event == 'generation_not_started' and action == 'reconcile_generation':
                if not facts.get('reason'):
                    raise ValueError('Provide evidence that generation did not start')
                item.update(state='not_started', lastError=facts['reason'])
            elif event == 'generation_session' and action == 'reconcile_generation':
                item.update(state='generating', sessionId=self.require_id(facts, 'sessionId'))
            elif event in ('generation_ready', 'generation_failed') and action == 'check_generation':
                item.update(state='generated' if event == 'generation_ready' else event,
                            generationId=self.require_id(facts, 'generationId'))
            elif event == 'candidate' and action == 'download':
                path = self.safe_path(facts['file'])
                self.checked_candidate({**item, 'file': str(path)}, facts['sha256'])
                metadata = {key: facts[key] for key in ('sourceSha256', 'sourceDuration',
                            'encodedDuration', 'channels', 'decodedPeakDbfs', 'filters') if key in facts}
                item.update(metadata, state='candidate', file=path.relative_to(self.root).as_posix(),
                            sha256=facts['sha256'])
            elif event == 'select' and action in ('select', 'authorize_deployment', 'upload'):
                if facts['sha256'] != item['sha256']:
                    raise ValueError('Selection hash does not match the candidate')
                self.checked_candidate(item, facts['sha256'])
                item['selectedSha256'] = facts['sha256']
            elif event in ('upload_operation', 'upload_asset', 'upload_not_started') and action == 'reconcile_upload':
                self.reconcile_upload(item, event, facts)
            elif event in ('studio_baseline', 'studio_readback'):
                self.record_studio(item, action, event, facts)
            else:
                raise ValueError(f'{event} cannot be recorded during {action}: {name}')
            self.save(batch)

    @staticmethod
    def require_id(facts, field):
        value = facts.get(field)
        if not isinstance(value, str) or not re.fullmatch(r'[A-Za-z0-9_-]+', value):
            raise ValueError('Invalid ' + field)
        return value

    @staticmethod
    def reconcile_upload(item, event, facts):
        if event == 'upload_operation':
            operation = facts['operation']
            if not OPERATION.fullmatch(operation):
                raise ValueError('Invalid upload operation path')
            item['uploadOperation'] = operation
        elif event == 'upload_asset':
            if not ASSET.fullmatch(str(facts['assetId'])):
                raise ValueError('Invalid asset ID')
            item['assetId'] = str(facts['assetId'])
        elif not facts.get('reason'):
            raise ValueError('Provide evidence that the upload did not start')
        item.pop('uploadUnknown', None)

    def manifest(self, batch):
        config = batch['deployment']
        path = self.safe_path(config['manifest'])
        return path, load_manifest(path, config['creatorType'], config['creatorId'])

    def destination(self, batch, item):
        base = self.safe_path(batch['deployment']['soundsDir'])
        before = item['manifestBaseline']
        suffix = Path(item.get('file', '')).suffix if batch.get('source') == 'commercial_sfx' else '.mp3'
        path = (base / (before or {}).get('file', item['name'] + suffix)).resolve()
        if not path.is_relative_to(base):
            raise ValueError('Sound destination is outside the sound directory')
        if path in (self.path, self.safe_path(batch['deployment']['manifest'])):
            raise ValueError('Sound destination overlaps batch metadata')
        return base, path

    def check_formal_baseline(self, batch, item, manifest):
        latest = manifest['sounds'].get(item['name'])
        selected = item.get('selectedSha256') or item['sha256']
        already_committed = bool(latest and latest.get('sha256') == selected
                                 and str(latest['assetId']) == item.get('assetId'))
        before = item['manifestBaseline']
        if not already_committed and latest != before:
            raise ValueError('Formal manifest changed during deployment')
        base, destination = self.destination(batch, item)
        for name, entry in manifest['sounds'].items():
            if name != item['name'] and (base / entry.get('file', name + '.mp3')).resolve() == destination:
                raise ValueError('Another formal sound uses this file: ' + name)
        if destination.exists() and sha256(destination) not in {selected, (before or {}).get('sha256')}:
            raise ValueError('Formal sound changed during deployment')
        return already_committed, base, destination

    def advance_cloud(self, name, key, session):
        with locked(self.path):
            batch = self.load()
            item = self.item(batch, name)
            action = self.action(batch, item)
            if action not in CLOUD:
                raise ValueError('No cloud action for ' + name)
            path = self.checked_candidate(item, item.get('selectedSha256') or item['sha256'])
            if action == 'upload':
                _, manifest = self.manifest(batch)
                old = manifest['sounds'].get(name)
                item['manifestBaseline'] = old
                _, destination = self.destination(batch, item)
                if old and not old.get('sha256'):
                    raise ValueError('Unknown legacy hash: ' + name)
                if destination.exists() and sha256(destination) != (old or {}).get('sha256', item['sha256']):
                    raise ValueError('Local sound differs from the formal manifest: ' + name)
                if old and old['sha256'] == item['sha256']:
                    item['assetId'] = str(old['assetId'])
                else:
                    item['uploadUnknown'] = True
                    self.save(batch)
                    config = batch['deployment']
                    try:
                        item['uploadOperation'] = start_upload(
                            session, key, name, path, config['creatorType'], config['creatorId'],
                            config['prefix'], expected_hash=item.get('selectedSha256') or item['sha256'])
                    except UploadNotStarted as error:
                        item.pop('uploadUnknown')
                        item['lastError'] = str(error)
                        self.save(batch)
                        return
                    item.pop('uploadUnknown')
                    item.pop('lastError', None)
                self.save(batch)
            if item.get('uploadOperation') and not item.get('assetId'):
                try:
                    asset = check_upload(session, key, item['uploadOperation'])
                except UploadOperationFailed as error:
                    item['uploadFailed'] = True
                    item['lastError'] = str(error)
                    self.save(batch)
                    return
                if asset:
                    item['assetId'] = asset
                    self.save(batch)
            elif action == 'check_review':
                item['review'] = check_moderation(session, key, item['assetId'])
                self.save(batch)

    @staticmethod
    def studio_target(item):
        name = 'BGMDay' if item['name'] == 'BGM' else item['name']
        if name in ('BGMDay', 'BGMNight'):
            return ['SoundService', name]
        category = item.get('category', SFX_CATEGORIES.get(name, 'Other'))
        if not NAME.fullmatch(category):
            raise ValueError('Invalid SFX category')
        return ['ReplicatedStorage', 'Sounds', category, name]

    def studio_code(self, name, apply=False, allow_unapproved=False):
        with locked(self.path):
            batch = self.load()
            item = self.item(batch, name)
            action = self.action(batch, item)
            if allow_unapproved and item.get('review', {}).get('status') == 'rejected':
                raise ValueError('Rejected audio cannot be applied to Studio')
            provisional = allow_unapproved and action == 'check_review'
            allowed = ('apply_studio',) if apply else (
                'read_studio', 'apply_studio', 'verify_studio')
            if not provisional and action not in allowed:
                raise ValueError('Studio action unavailable during ' + action)
            self.checked_candidate(item, item.get('selectedSha256') or item['sha256'])
            if apply:
                _, manifest = self.manifest(batch)
                self.check_formal_baseline(batch, item, manifest)
            config = batch['deployment']
            target = self.studio_target(item)
            baseline = item.get('studioBaseline', {})
            arguments = json.dumps(json.dumps({
                'target': target, 'before': baseline, 'after': 'rbxassetid://' + item['assetId'],
                'looped': bool(item.get('loop', target[0] == 'SoundService')),
                'tuning': item.get('tuning'),
            }))
            creator_enum = 'Group' if config['creatorType'] == 'group' else 'User'
            code = f"""assert(game.PlaceId == {batch['placeId']}, "Place mismatch")
assert(game.CreatorType == Enum.CreatorType.{creator_enum} and game.CreatorId == {config['creatorId']}, "Creator mismatch")
assert(not game:GetService("RunService"):IsRunning(), "Edit mode required")
{f'assert(game.GameId == {batch["universeId"]}, "Universe mismatch")' if 'universeId' in batch else ''}
local http = game:GetService("HttpService")
local args = http:JSONDecode({arguments})
local target = args.target
local parent = game:GetService(target[1])
local name = target[#target]
for i = 2, #target - 1 do
    parent = parent and parent:FindFirstChild(target[i])
    assert(not parent or parent:IsA("Folder"), "Sound folder conflict")
end
local sound = parent and parent:FindFirstChild(name)
assert(not sound or sound:IsA("Sound"), "Sound instance conflict")
if target[1] == "ReplicatedStorage" then
    local root = game:GetService("ReplicatedStorage"):FindFirstChild("Sounds")
    if root then
        for _, instance in root:GetDescendants() do
            assert(instance.Name ~= name or not instance:IsA("Sound") or instance == sound, "Sound name already used elsewhere")
        end
    end
end
"""
            if apply:
                if provisional:
                    code += """if not sound or sound.SoundId ~= args.after then
    if not sound then
        parent = game:GetService(target[1])
        for i = 2, #target - 1 do
            local child = parent:FindFirstChild(target[i])
            if not child then
                child = Instance.new("Folder")
                child.Name = target[i]
                child.Parent = parent
            end
            parent = child
        end
        sound = Instance.new("Sound")
        sound.Name = name
        sound.Looped = args.looped
        if args.tuning then
            sound.Volume = args.tuning.volume
            sound.RollOffMinDistance = args.tuning.rollOffMinDistance
            sound.RollOffMaxDistance = args.tuning.rollOffMaxDistance
            sound.RollOffMode = Enum.RollOffMode.InverseTapered
        end
        sound.SoundId = args.after
        sound.Parent = parent
    end
    sound.SoundId = args.after
end
"""
                    item['provisionalStudioApplied'] = True
                    item['provisionalAssetId'] = item['assetId']
                    self.save(batch)
                else:
                    code += """if not sound or sound.SoundId ~= args.after then
    local before = args.before
    assert((sound ~= nil) == before.present, "Sound presence changed")
    if sound then
        assert(sound.SoundId == before.soundId and sound.Looped == before.looped
            and sound.PlaybackSpeed == before.playbackSpeed, "Sound changed since read")
        if args.tuning then
            assert(sound.Volume == before.volume and sound.RollOffMinDistance == before.rollOffMinDistance
                and sound.RollOffMaxDistance == before.rollOffMaxDistance
                and sound.RollOffMode.Name == before.rollOffMode, "Sound tuning changed since read")
        end
    else
        parent = game:GetService(target[1])
        for i = 2, #target - 1 do
            local child = parent:FindFirstChild(target[i])
            if not child then
                child = Instance.new("Folder")
                child.Name = target[i]
                child.Parent = parent
            end
            parent = child
        end
        sound = Instance.new("Sound")
        sound.Name = name
        sound.Looped = args.looped
        if args.tuning then
            sound.Volume = args.tuning.volume
            sound.RollOffMinDistance = args.tuning.rollOffMinDistance
            sound.RollOffMaxDistance = args.tuning.rollOffMaxDistance
            sound.RollOffMode = Enum.RollOffMode.InverseTapered
        end
        sound.SoundId = args.after
        sound.Parent = parent
    end
    sound.SoundId = args.after
end
"""
                    item['studioRequested'] = True
                    self.save(batch)
            code += """if not sound then return http:JSONEncode({present = false}) end
local receipt = {present = true, soundId = sound.SoundId, looped = sound.Looped,
    playbackSpeed = sound.PlaybackSpeed}
if args.tuning then
    receipt.volume = sound.Volume
    receipt.rollOffMinDistance = sound.RollOffMinDistance
    receipt.rollOffMaxDistance = sound.RollOffMaxDistance
    receipt.rollOffMode = sound.RollOffMode.Name
end
return http:JSONEncode(receipt)
"""
            return code

    def record_studio(self, item, action, event, facts):
        if type(facts.get('present')) is not bool:
            raise ValueError('Studio receipt must include presence')
        if facts['present'] and (not isinstance(facts.get('soundId'), str)
                                 or type(facts.get('looped')) is not bool
                                 or type(facts.get('playbackSpeed')) not in (float, int)):
            raise ValueError('Incomplete Studio receipt')
        tuning = item.get('tuning')
        distances = ('volume', 'rollOffMinDistance', 'rollOffMaxDistance')
        if tuning and facts['present'] and (
                any(type(facts.get(key)) not in (float, int) for key in distances)
                or not isinstance(facts.get('rollOffMode'), str)):
            raise ValueError('Incomplete Studio tuning receipt')
        if event == 'studio_baseline' and action == 'read_studio':
            item['studioBaseline'] = facts
            return
        if event != 'studio_readback' or action not in ('apply_studio', 'verify_studio'):
            raise ValueError('Unexpected Studio readback')
        old = item['studioBaseline']
        if facts == old and facts.get('soundId') != 'rbxassetid://' + item['assetId']:
            item.pop('studioRequested', None)
            return
        if not facts['present'] or facts.get('soundId') != 'rbxassetid://' + item['assetId']:
            raise ValueError('Studio readback differs from the expected asset')
        target = self.studio_target(item)
        looped = old['looped'] if old['present'] else bool(item.get('loop', target[0] == 'SoundService'))
        speed = old['playbackSpeed'] if old['present'] else 1
        if tuning:
            expected = old if old['present'] else {**tuning, 'rollOffMode': 'InverseTapered'}
            if (any(abs(facts[key] - expected[key]) > 1e-5 for key in distances)
                    or facts['rollOffMode'] != expected['rollOffMode']):
                raise ValueError('Studio mix or distance mismatch')
        if facts['looped'] != looped or facts['playbackSpeed'] != speed:
            raise ValueError('Studio readback tuning mismatch')
        item['studioVerified'] = facts

    def finalize(self, name):
        # The manifest lock also serializes finalization of different batches.
        with locked(self.path):
            batch = self.load()
            item = self.item(batch, name)
            if self.action(batch, item) != 'finalize':
                raise ValueError('Studio readback must succeed before finalization')
            selected = item.get('selectedSha256') or item['sha256']
            source = self.checked_candidate(item, selected)
            path = self.safe_path(batch['deployment']['manifest'])
            path.parent.mkdir(parents=True, exist_ok=True)
            with locked(path):
                _, manifest = self.manifest(batch)
                before = item['manifestBaseline']
                already_committed, base, destination = self.check_formal_baseline(batch, item, manifest)
                if not destination.exists() or sha256(destination) != selected:
                    atomic_write(destination, source.read_bytes())
                if not already_committed:
                    history = list((before or {}).get('history', []))
                    if before:
                        history.append({key: value for key, value in before.items() if key != 'history'})
                    now = datetime.now(timezone.utc).isoformat()
                    manifest['sounds'][name] = {
                        'name': name, 'assetId': item['assetId'], 'rbxassetid': 'rbxassetid://' + item['assetId'],
                        'file': destination.relative_to(base).as_posix(), 'fileSize': destination.stat().st_size,
                        'sha256': selected, 'uploadedAt': now, 'history': history,
                    }
                    manifest['updatedAt'] = now
                    write_json(path, manifest)
            item['finalized'] = True
            self.save(batch)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('batch', type=Path)
    parser.add_argument('--root', type=Path, default=Path.cwd())
    commands = parser.add_subparsers(dest='command', required=True)
    commands.add_parser('status')
    claim = commands.add_parser('claim')
    claim.add_argument('names', nargs='+')
    record = commands.add_parser('record')
    record.add_argument('name')
    record.add_argument('event')
    record.add_argument('receipt', nargs='?', help='JSON file, or omit to read standard input')
    configure = commands.add_parser('authorize')
    configure.add_argument('--creator-type', required=True, choices=['group', 'user'])
    configure.add_argument('--creator-id', required=True)
    configure.add_argument('--prefix', required=True)
    configure.add_argument('--sounds-dir', required=True)
    configure.add_argument('--manifest', required=True)
    cloud = commands.add_parser('resume')
    cloud.add_argument('--api-key-env', default='ROBLOX_API_KEY')
    studio = commands.add_parser('studio')
    studio.add_argument('name')
    studio.add_argument('--apply', action='store_true')
    studio.add_argument('--allow-unapproved', action='store_true')
    args = parser.parse_args()
    batch = AudioBatch(args.batch, args.root)
    if args.command == 'status':
        print(json.dumps(batch.status(), ensure_ascii=False))
    elif args.command == 'claim':
        print(json.dumps(batch.claim_generation(args.names)))
    elif args.command == 'record':
        facts = json.loads(Path(args.receipt).read_text(encoding='utf-8') if args.receipt else sys.stdin.read())
        batch.record(args.name, args.event, facts)
    elif args.command == 'authorize':
        batch.configure(args.creator_type, args.creator_id, args.prefix, args.sounds_dir, args.manifest)
    elif args.command == 'studio':
        print(batch.studio_code(args.name, args.apply, allow_unapproved=args.allow_unapproved), end='')
    elif args.command == 'resume':
        key = os.environ.get(args.api_key_env)
        errors = {}
        with requests.Session() as session:
            for row in batch.status():
                name, action = row['name'], row['action']
                try:
                    if action in CLOUD:
                        if not key:
                            raise ValueError('Missing credential environment variable: ' + args.api_key_env)
                        batch.advance_cloud(name, key, session)
                        # Upload can return a ready asset in this pass. Do not poll a pending operation twice.
                        current = batch.load()
                        if action != 'check_review' and batch.action(current, batch.item(current, name)) == 'check_review':
                            batch.advance_cloud(name, key, session)
                    if action == 'finalize':
                        batch.finalize(name)
                except (ValueError, OSError, RuntimeError, requests.RequestException) as error:
                    errors[name] = type(error).__name__ + (': ' + str(error) if isinstance(error, ValueError) else '')
        print(json.dumps({'items': batch.status(), 'errors': errors}, ensure_ascii=False))
        return int(bool(errors))
    return 0


if __name__ == '__main__':
    try:
        raise SystemExit(main())
    except (ValueError, OSError, KeyError) as error:
        sys.exit(str(error))
