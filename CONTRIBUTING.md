# Contributing to AI Bridge Manager

感谢你愿意为此项目贡献代码！

## 本地开发环境

- Windows 10/11
- Python 3.11+
- PowerShell 5.1+
- `uv`（推荐）或 `pip`

## 初始化

```powershell
# 克隆仓库
git clone https://github.com/your-username/ai-bridge-manager.git
cd ai-bridge-manager

# 安装 Python 依赖
pip install -r requirements.txt

# 安装 Codex 桥接工具
uv tool install deepseek2responses

# 配置环境变量
copy .env.example .env
# 然后编辑 .env 填入你的 DEEPSEEK_API_KEY
```

## 代码规范

- PowerShell 脚本使用 UTF-8 with BOM 编码
- 不要硬编码 API Key，使用环境变量
- 函数和变量名用英文，注释可以用中文
- PowerShell 变量避免使用 `$pid` 等内置变量名

## 提交 PR 的流程

1. Fork 本仓库
2. 创建功能分支：`git checkout -b feat/your-feature`
3. 提交更改：`git commit -m "feat: add xxx"`
4. 推送分支：`git push origin feat/your-feature`
5. 提交 Pull Request

## 安全注意事项

- 提交前检查是否包含 API Key、Token 等敏感信息
- `.env` 文件和 `*_key.*` 文件已加入 `.gitignore`
- 日志文件不要提交到仓库
