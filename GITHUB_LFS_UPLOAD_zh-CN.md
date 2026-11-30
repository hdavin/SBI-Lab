# 使用 Git LFS 上传项目到 GitHub

脚本：`upload_github_lfs.py`。支持 macOS、Windows 和 Linux，使用 Python 标准库，不需要额外安装 Python 包。

## 1. 准备环境

安装 Python 3、Git 和 Git LFS。先检查：

```text
git --version
git lfs version
```

macOS 可通过 Homebrew 安装 `git-lfs`；Windows 可安装 Git for Windows 和 Git LFS。安装说明见 [Git LFS 官方网站](https://git-lfs.com/)。

在 GitHub 创建目标仓库。首次上传当前没有提交的本地项目时，目标仓库应为空，不要预先勾选生成 README、LICENSE 或 `.gitignore`。如远程已有项目，先克隆或同步其历史，再运行脚本。

使用已有 Git 凭据管理器或 SSH 完成登录。不要将 Token 放进仓库地址、脚本或提交文件。Git 提交还需要 `user.name` 和 `user.email`；可以通过脚本的 `--name`、`--email` 仅配置当前仓库。

## 2. 先预览

在本项目目录运行：

```bash
python3 upload_github_lfs.py --dry-run
```

Windows PowerShell 中将 `python3` 换为 `py -3`：

```powershell
py -3 upload_github_lfs.py --dry-run
```

当前项目已配置 `origin`，因此通常不需要再次传入仓库地址。预览显示候选文件数量、总体积及预计 LFS 体积，不改写项目、Git 配置或暂存区，不访问远程。

尚未配置远程地址的项目，可先指定地址预览：

```bash
python3 upload_github_lfs.py --repo https://github.com/YOUR_NAME/YOUR_REPO.git --dry-run
```

## 3. 执行上传

等待实验计算和写盘结束后，再运行上传，避免把正在变化的检查点作为固定实验结果提交。

已有正确 `origin` 时：

```bash
python3 upload_github_lfs.py
```

新项目或没有配置远程地址时：

```bash
python3 upload_github_lfs.py --repo https://github.com/YOUR_NAME/YOUR_REPO.git
```

首次提交默认使用 `main`。已有提交时默认使用当前分支；脚本不会自动切换或重命名已有分支。其他常用参数：

```bash
python3 upload_github_lfs.py --branch main --message "Upload APT experiments"
python3 upload_github_lfs.py --name "Your Name" --email "you@example.com"
python3 upload_github_lfs.py --project-dir "/path/to/project" --repo git@github.com:YOUR_NAME/YOUR_REPO.git
```

Windows 示例：

```powershell
py -3 upload_github_lfs.py --repo https://github.com/YOUR_NAME/YOUR_REPO.git
```

脚本会依次检查仓库和远程历史、在本仓库启用 LFS、补充忽略规则、配置跟踪、暂存和重新应用 LFS 规则、创建提交、检查 LFS 指针、上传大文件并推送分支。它会提交本项目全部未被忽略的当前改动；不是只上传脚本文件。

已有远程地址与 `--repo` 不同会停止，不自动改写。可用 `--remote github --repo ...` 新增另一个远程名称。脚本不强推、不重置文件、不自动合并不相关历史；远程领先或暂存区已有内容时，需要先自行处理。

为使预检目标与实际上传目标一致，所用远程必须只有一个推送地址，且与抓取地址一致。自定义 `lfs.url`、`lfs.pushurl`、远程 LFS 地址或 `.lfsconfig` 中的地址覆盖，需要先单独核对处理；脚本不会自动向这些覆盖后的地址上传。

## 4. 文件范围

- `.mat`、`.fig`、`.csv`、PDF、常见位图、压缩包和若干数据格式默认由 LFS 管理。
- 其他文件达到 50 MiB 时，自动按具体文件名加入 LFS；可用 `--large-mib` 调整阈值。
- MATLAB/Python 源码、Markdown 说明等通常保留为普通 Git 文件；SVG 默认也是普通文本文件，达到阈值时才转 LFS。
- 保留六个原始网络数据目录及正式实验结果，不将全部 MAT/CSV 或历史源码备份一概忽略。
- 忽略操作系统文件、依赖环境、缓存、MATLAB 自动保存文件、临时检查点，以及本地 `runtime` 和邮件授权码配置等。
- `.gitignore` 和 `.gitattributes` 会与代码一并提交。已有忽略规则保留；补充忽略规则不会自动移除历史中已经跟踪的文件。

若 Git 已经跟踪 `.env`、根目录 `runtime` 或本机邮件配置，脚本会停止；当前分支旧历史中仍包含这些路径时也会停止，避免仅从工作区删除后继续发布旧内容。它不替代对其他文件内容的人工检查。

只添加 LFS 跟踪规则不会重写旧提交。脚本对当前文件执行 `git add --renormalize`，但若旧历史已含超过 100 MiB 的普通 Git 对象，会停止。此时应先备份，再根据 [Git LFS 迁移说明](https://github.com/git-lfs/git-lfs/blob/main/docs/man/git-lfs-migrate.adoc) 单独处理；脚本不会自动改写历史。

## 5. 体积与重试

本项目检查时约为 5.54 GB，主要是 MAT 数据及结果，首次执行会在 `.git/lfs/objects` 中保存 LFS 对象并上传，需预留相应磁盘空间和传输时间。GitHub 的 LFS 单文件限制、存储及传输额度取决于账号方案，上传前查看仓库账号的额度设置，见 [GitHub LFS 说明](https://docs.github.com/en/repositories/working-with-files/managing-large-files/about-git-large-file-storage)。

网络失败时，本地提交和 LFS 对象不会被删除。若工作区及暂存区正常，可重新运行脚本；已存在的对象会由 LFS 检查，脚本不保证所有网络中断都能在同一字节位置继续。

如果失败发生在暂存后、提交前，先执行 `git status`，自行处理已暂存文件后再重试；脚本不会为恢复运行而清空你的暂存区。

其他电脑获取完整文件：

```bash
git clone https://github.com/YOUR_NAME/YOUR_REPO.git
cd YOUR_REPO
git lfs install
git lfs pull
```

仅查看 GitHub 上的 LFS 指针文本，不代表数据丢失；需通过 Git LFS 下载实际文件。配置过程参考 [GitHub 官方配置文档](https://docs.github.com/en/repositories/working-with-files/managing-large-files/configuring-git-large-file-storage)。
