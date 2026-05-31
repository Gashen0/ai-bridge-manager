# AI Bridge Manager

> 统一管理 AI 客户端的本地协议桥接，让 Codex 和 Claude 都能使用 DeepSeek 模型。

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Python](https://img.shields.io/badge/python-3.11+-blue.svg)](requirements.txt)
[![PowerShell](https://img.shields.io/badge/powershell-5.1+-blue.svg)](bridge/)

---

## 概述

**AI Bridge Manager** 是一个 Windows 托盘工具，管理两个本地协议桥接服务：

| 服务 | 协议转换 | 端口 | 用途 |
|---|---|---|---|
| **Codex Bridge** | OpenAI Responses API → Chat Completions | 4000 | OpenAI Codex 连接 DeepSeek |
| **Claude Proxy** | Anthropic API → Chat Completions | 4001 | Claude Code 连接 DeepSeek |

通过托盘图标一键启停，无需每次手动敲命令。

---

## 快速开始

### 前置要求

- Windows 10/11
- Python 3.11+
- PowerShell 5.1+

### 安装

```powershell
# 1. 克隆仓库
git clone https://github.com/your-username/ai-bridge-manager.git
cd ai-bridge-manager

# 2. 安装 Python 依赖
pip install -r requirements.txt

# 3. 安装 Codex 桥接工具
uv tool install deepseek2responses

# 4. 配置 API Key
copy .env.example .env
# 编辑 .env，填入你的 DeepSeek API Key
```

### 一键启动

```powershell
# 双击 bridge\bridge-tray.vbs（推荐）
# 或者命令行：
.\bridge\bridge-manager.ps1 start all
```

托盘图标出现在右下角，右键菜单即可控制。

---

## 使用指南

### 托盘管理

双击 `bridge\bridge-tray.vbs` → 右下角托盘图标 → 右键菜单：

```
┌───────────────────────────────────┐
│ Codex: Running / Stopped          │
│ Claude: Running / Stopped         │
├───────────────────────────────────┤
│ Start Codex / Stop Codex          │
│ Start Claude / Stop Claude        │
├───────────────────────────────────┤
│ Open Log Folder                   │
├───────────────────────────────────┤
│ Quit                              │
└───────────────────────────────────┘
```

### 命令行管理

```powershell
.\bridge\bridge-manager.ps1 start codex     # 启动 Codex 桥接
.\bridge\bridge-manager.ps1 start claude    # 启动 Claude 代理
.\bridge\bridge-manager.ps1 status all      # 查看全部状态
.\bridge\bridge-manager.ps1 stop all        # 全部停止
```

### Codex 配置

修改 `~/.codex/config.toml`：

```toml
model_provider = "deepseek_bridge"
model = "deepseek-v4-flash"

[model_providers.deepseek_bridge]
name = "DeepSeek V4 Bridge"
base_url = "http://127.0.0.1:4000/v1"
wire_api = "responses"
requires_openai_auth = false
env_key = "DEEPSEEK_API_KEY"
```

---

## 项目结构

```
ai-bridge-manager/
├── bridge/                    # 核心源代码
│   ├── bridge-tray.vbs        # 托盘启动器（双击运行）
│   ├── bridge-tray.ps1        # 托盘管理程序
│   ├── bridge-manager.ps1     # 命令行管理工具
│   └── proxy.py               # Claude ↔ DeepSeek 协议代理
│
├── .env.example               # 环境变量模板
├── .gitignore                 # Git 忽略规则
├── requirements.txt           # Python 依赖
├── LICENSE                    # MIT 开源协议
├── CONTRIBUTING.md            # 贡献指南
├── SETUP.md                   # 部署检查清单
└── README.md
```

---

## 技术原理

```
┌──────────┐   Responses API    ┌──────────────┐   Chat Completions   ┌──────────┐
│  Codex   │ ──── port 4000 ──▶ │  Bridge      │ ────────────────────▶ │ DeepSeek │
│  Desktop │ ◀───────────────── │  (Python)    │ ◀──────────────────── │  V4 API  │
└──────────┘                    └──────────────┘                      └──────────┘

┌──────────┐   Anthropic API    ┌──────────────┐   Chat Completions   ┌──────────┐
│  Claude  │ ──── port 4001 ──▶ │  proxy.py    │ ────────────────────▶ │ DeepSeek │
│  Code    │ ◀───────────────── │  (FastAPI)   │ ◀──────────────────── │  V4 API  │
└──────────┘                    └──────────────┘                      └──────────┘
```

---

## 环境变量

| 变量 | 必填 | 说明 |
|---|---|---|
| `DEEPSEEK_API_KEY` | ✅ | DeepSeek API 密钥 |

复制 `.env.example` 为 `.env` 并填入你的密钥。

---

## 常见问题

**Q: 启动报错 "端口已被占用"？**
A: 先 Stop 对应的服务再重试，或者检查是否有其他程序占用了 4000/4001 端口。

**Q: Codex 连不上桥接？**
A: 确认 `~/.codex/config.toml` 中的 `base_url` 指向 `http://127.0.0.1:4000/v1`。

**Q: Claude 启动失败？**
A: 检查 Python 依赖：`pip install fastapi uvicorn httpx`

---

## 许可证

[MIT](LICENSE)
