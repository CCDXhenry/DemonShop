# 龙头配音 A 版

优先直接复用项目正式 WAV。新台词用公共技能 `voxcpm2-voice`，在任务顶层指定 `"reference": "~/.cache/voxcpm2/DemonShop-A.wav"`。本机原始参考缺失时可使用项目 `Assets/Sounds/Opening/OpeningVoice1.wav` 的绝对路径，成品参考会带有后期处理。

DemonShop 原始 A 版声线来自种子 814，原句为 “Take your time... working for me...”，表演指令为 “A mature male villain, extremely deep gravelly bass voice, theatrical, sneering with cruel amusement, slowly taunting his captive”。原始参考 SHA-256 为 `506b33908761b29ac358e255193fe3340e00d663f073f1d7af4cab788a590023`。这条参考仅用于该角色。不同平台或模型版本不保证逐字节复现。

## 复现用任务

首句不设参考，后两句自动使用首句的原始录音。项目本地生成时保留以下语气和停顿。

```json
{
  "lines": [
    {"name":"OpeningVoice1","text":"Take your time... working for me...","style":"A mature male villain, extremely deep gravelly bass voice, theatrical, sneering with cruel amusement, slowly taunting his captive","seed":814},
    {"name":"OpeningVoice2","text":"until you find your soul.","style":"Menacing, a low rasp, mocking emphasis on the last word, growing darker","seed":907},
    {"name":"FinaleVoice","text":"No! That's mine!","style":"Shouting in explosive rage, a desperate hoarse roar, loud and fast","seed":520,"loud":true,"max_seconds":1.68}
  ]
}
```
