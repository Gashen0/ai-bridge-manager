# 部署检查清单

## 首次部署

```powershell
# Step 1: 安装 Python 依赖
pip install -r requirements.txt

# Step 2: 安装 Codex 桥接
uv tool install deepseek2responses

# Step 3: 配置 API Key
copy .env.example .env
notepad .env   # 填入你的 DEEPSEEK_API_KEY

# Step 4: 验证环境
powershell -ExecutionPolicy Bypass -File bridge\bridge-manager.ps1 status all
```

## 启动顺序

```
1. 双击 bridge\bridge-tray.vbs     → 托盘图标出现
2. 右键 → Start Claude              → proxy.py 启动（端口 4001）
3. 右键 → Start Codex               → deepseek2responses 启动（端口 4000）
4. 打开 Codex 桌面版 / Claude Code  → 开始使用
5. 用完 → 右键 → Quit               → 全部清理
```

## 版本升级

```powershell
uv tool upgrade deepseek2responses
pip install --upgrade -r requirements.txt
```
