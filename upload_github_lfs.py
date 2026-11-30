#!/usr/bin/env python3
"""Upload this project using Git LFS; --dry-run does not change the project or contact GitHub."""
import argparse
import fnmatch
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit


MIB = 1024 * 1024
LFS_SUFFIXES = {'.mat', '.fig', '.csv', '.pdf', '.png', '.jpg', '.jpeg',
                '.tif', '.tiff', '.zip', '.7z', '.gz', '.tar', '.npy',
                '.npz', '.h5', '.hdf5', '.parquet', '.pcap', '.pcapng'}
IGNORE_DIRS = {'.git', '__pycache__', '.pytest_cache', '.venv', 'venv', 'node_modules'}
IGNORE_RULES = ['.DS_Store', 'Thumbs.db', '__pycache__/', '.pytest_cache/',
                '.venv/', 'venv/', 'node_modules/', '/runtime/', '*.pyc',
                '*.pyo', '*.asv', '*~', '*.tmp', '*.tmp.mat', '*.next.mat',
                '.env', '.env.*', '!.env.example',
                '/config/password_recovery.json']


class UploadError(Exception):
    pass


def git(root, *args, input_data=None, stream=False, allowed=(0,), git_dir=None):
    command = ['git', '--no-optional-locks', '-C', str(root)]
    if git_dir is not None:
        command += ['--git-dir=' + str(git_dir), '--work-tree=' + str(root)]
    command += list(args)
    result = subprocess.run(command, input=input_data,
                            stdout=None if stream else subprocess.PIPE,
                            stderr=None if stream else subprocess.PIPE)
    if result.returncode not in allowed:
        detail = '' if stream else (result.stderr or b'').decode('utf-8', 'replace').strip()
        raise UploadError('Git 操作失败：' + args[0] + ('\n' + detail if detail else ''))
    return result


def output(root, *args, **kwargs):
    return git(root, *args, **kwargs).stdout.decode('utf-8', 'surrogateescape').strip()


def has_head(root):
    return git(root, 'rev-parse', '--verify', 'HEAD', allowed=(0, 128)).returncode == 0


def validate_remote(value):
    if not value or value.startswith('-') or any(c in value for c in '\r\n\0'):
        raise UploadError('远程仓库地址无效。')
    parsed = urlsplit(value)
    if parsed.scheme in {'http', 'https'} and (parsed.username or parsed.password or parsed.query or parsed.fragment):
        raise UploadError('请使用不含账号、Token 或查询参数的仓库地址，通过 Git 凭据管理器或 SSH 登录。')


def private_path(name):
    path = Path(name)
    return (bool(path.parts) and path.parts[0] == 'runtime'
            or name == 'config/password_recovery.json'
            or path.name == '.env'
            or path.name.startswith('.env.') and path.name != '.env.example')


def ignore_path(name):
    path = Path(name)
    if any(part in IGNORE_DIRS for part in path.parts[:-1]):
        return True
    if private_path(name):
        return True
    if path.name == '.env.example':
        return False
    return any(fnmatch.fnmatchcase(path.name, pattern) for pattern in IGNORE_RULES
               if '/' not in pattern and not pattern.startswith('!'))


def candidate_files(root, existing):
    # Git itself interprets existing .gitignore rules, including on an uninitialized project.
    if existing:
        raw = git(root, 'ls-files', '--cached', '--others', '--exclude-standard', '-z').stdout
    else:
        with tempfile.TemporaryDirectory(prefix='github-lfs-preview-') as tmp:
            git(Path(tmp), 'init', '--quiet')
            raw = git(root, 'ls-files', '--others', '--exclude-standard', '-z',
                      git_dir=Path(tmp) / '.git').stdout
    names = {os.fsdecode(name) for name in raw.split(b'\0') if name}
    candidates = []
    for name in sorted(names):
        if ignore_path(name):
            continue
        path = root / name
        if path.is_symlink():
            raise UploadError('请先处理项目中的符号链接，再上传：' + name)
        if path.is_file():
            candidates.append((name, path.stat().st_size))
    return candidates


def check_blobs(root, objects, title):
    if not objects:
        return
    data = git(root, 'cat-file', '--batch-check=%(objectname) %(objecttype) %(objectsize)',
               input_data=('\n'.join(objects) + '\n').encode('ascii')).stdout
    oversized = []
    for line in data.decode('ascii').splitlines():
        fields = line.split()
        if len(fields) == 3 and fields[1] == 'blob' and int(fields[2]) > 100 * MIB:
            oversized.append(fields[0])
    if oversized:
        raise UploadError(title + '中仍有超过 100 MiB 的普通 Git 对象。\n'
                          '不要强推；请先按说明处理历史大文件或 LFS 规则。对象：' + ', '.join(oversized[:5]))


def append_ignore_rules(root):
    path = root / '.gitignore'
    old = path.read_text(encoding='utf-8') if path.exists() else ''
    missing = [rule for rule in IGNORE_RULES if rule not in old.splitlines()]
    if missing:
        path.write_text(old.rstrip('\n') + '\n\n# Git LFS upload: local/transient files\n'
                        + '\n'.join(missing) + '\n', encoding='utf-8')


def lfs_attributes(root, names):
    if not names:
        return {}
    data = b''.join(os.fsencode(name) + b'\0' for name in names)
    values = git(root, 'check-attr', '-z', '--stdin', 'filter', input_data=data).stdout.split(b'\0')
    return {os.fsdecode(values[i]): values[i + 2] for i in range(0, len(values) - 1, 3)}


def upload(args):
    root = Path(args.project_dir).expanduser().resolve()
    if not root.is_dir():
        raise UploadError('项目目录不存在：' + str(root))
    git(root, '--version')
    git(root, 'lfs', 'version')
    located = git(root, 'rev-parse', '--show-toplevel', allowed=(0, 128))
    existing = located.returncode == 0
    if existing and Path(os.fsdecode(located.stdout).strip()).resolve() != root:
        raise UploadError('该目录位于另一个 Git 仓库内部。请指定完整仓库根目录，避免上传父项目。')
    head = existing and has_head(root)
    current = output(root, 'symbolic-ref', '--quiet', '--short', 'HEAD', allowed=(0, 1)) if existing else ''
    if head and not current:
        raise UploadError('当前为 detached HEAD；请先切换到要上传的分支。')
    branch = args.branch or (current if head else 'main')
    git(root, 'check-ref-format', '--branch', branch)
    if head and branch != current:
        raise UploadError('当前分支与 --branch 不同；请先自行切换分支，脚本不会覆盖或重命名已有分支。')
    if existing:
        if git(root, 'diff', '--cached', '--quiet', allowed=(0, 1)).returncode:
            raise UploadError('暂存区已有内容。请先自行提交或处理暂存内容，再运行脚本。')
        if output(root, 'ls-files', '--unmerged'):
            raise UploadError('仓库存在未解决的合并冲突。')
    configured = output(root, 'remote', 'get-url', args.remote, allowed=(0, 2, 128)) if existing else ''
    if configured:
        push_urls = output(root, 'remote', 'get-url', '--push', '--all', args.remote).splitlines()
        if push_urls != [configured]:
            raise UploadError('远程的抓取与推送地址不同，或配置了多个推送地址。请使用抓取/推送地址一致的专用远程名称。')
    if args.repo and configured and args.repo.rstrip('/') != configured.rstrip('/'):
        raise UploadError('指定的 --repo 与已有远程地址不同；不会覆盖原地址。可使用另一个 --remote 名称。')
    remote_url = args.repo or configured
    if not remote_url:
        raise UploadError('未配置远程仓库。请先在 GitHub 创建仓库，并使用 --repo 传入其 HTTPS 或 SSH 地址。')
    validate_remote(remote_url)
    if not args.remote or args.remote.startswith('-') or any(c in args.remote for c in '\r\n\0'):
        raise UploadError('远程名称无效。')
    if existing:
        tracked = git(root, 'ls-files', '-z').stdout.split(b'\0')
        if any(private_path(os.fsdecode(name)) for name in tracked if name):
            raise UploadError('Git 已跟踪本地账号/邮件配置或 .env 文件。忽略规则不会取消已有跟踪，请先自行处理后再上传。')
    endpoint_keys = ['lfs.url', 'lfs.pushurl', 'remote.' + args.remote + '.lfsurl',
                     'remote.' + args.remote + '.lfspushurl']
    for key in endpoint_keys:
        if output(root, 'config', '--get', key, allowed=(0, 1)):
            raise UploadError('检测到自定义 LFS 服务地址；请先核对并处理该配置，脚本不自动向覆盖后的服务上传。')
        lfs_config = root / '.lfsconfig'
        if lfs_config.exists() and output(root, 'config', '--file', str(lfs_config), '--get', key, allowed=(0, 1)):
            raise UploadError('.lfsconfig 指定了自定义 LFS 地址；请先核对并处理，脚本不自动上传。')
    if head:
        objects = output(root, 'rev-list', '--objects', 'HEAD').splitlines()
        if any(private_path(line.partition(' ')[2]) for line in objects if ' ' in line):
            raise UploadError('当前分支历史中包含本地账号/邮件配置或 .env 路径。即使已删除，历史仍会上传；请先单独清理历史。')
        check_blobs(root, [line.split(' ', 1)[0] for line in objects], '已有历史')
    candidates = candidate_files(root, existing)
    threshold = args.large_mib * MIB
    lfs_files = [(name, size) for name, size in candidates
                 if Path(name).suffix.lower() in LFS_SUFFIXES or size >= threshold]
    print('项目：' + str(root), flush=True)
    print('分支：' + branch + '；远程名称：' + args.remote, flush=True)
    print('候选文件：%d；总大小：%.2f GiB；预计 LFS：%d 个 / %.2f GiB' %
          (len(candidates), sum(s for _, s in candidates) / 1024**3,
           len(lfs_files), sum(s for _, s in lfs_files) / 1024**3), flush=True)
    if args.dry_run:
        print('预览完成：未修改项目、Git 配置或暂存区，也未连接远程。', flush=True)
        return
    for field, supplied in [('name', args.name), ('email', args.email)]:
        if not supplied and not output(root, 'config', '--get', 'user.' + field, allowed=(0, 1)):
            raise UploadError('缺少 Git user.' + field + '；请设置 Git 身份，或使用 --' + field + '。')
    # Check the destination before staging gigabytes of data. No force/automatic unrelated merge.
    refs = output(root, 'ls-remote', '--heads', '--tags', remote_url)
    if refs and not head:
        raise UploadError('远程仓库已有提交。首次上传请使用空仓库；已有项目应先克隆/同步远程历史。')
    target = next((line.split()[0] for line in refs.splitlines()
                   if line.endswith('\trefs/heads/' + branch)), None)
    if not existing:
        git(root, 'init', '--quiet')
    if not head:
        git(root, 'symbolic-ref', 'HEAD', 'refs/heads/' + branch)
    for field, supplied in [('name', args.name), ('email', args.email)]:
        if supplied:
            git(root, 'config', '--local', 'user.' + field, supplied)
    if not configured:
        git(root, 'remote', 'add', args.remote, remote_url)
    if target:
        git(root, 'fetch', '--no-tags', args.remote, branch, stream=True)
        if git(root, 'merge-base', '--is-ancestor', target, 'HEAD', allowed=(0, 1)).returncode:
            raise UploadError('远程分支包含本地尚未合入的历史。请先同步；脚本不会强推或自动合并。')
    print('配置本仓库的 Git LFS 和忽略规则……', flush=True)
    git(root, 'lfs', 'install', '--local')
    append_ignore_rules(root)
    # Track every case spelling actually present, including .MAT and .Csv.
    suffixes = sorted(LFS_SUFFIXES | {Path(n).suffix for n, _ in lfs_files if Path(n).suffix.lower() in LFS_SUFFIXES})
    git(root, 'lfs', 'track', *['*' + suffix for suffix in suffixes])
    exact_names = [name for name, _ in lfs_files if Path(name).suffix.lower() not in LFS_SUFFIXES]
    tracked_filters = lfs_attributes(root, exact_names)
    for name in exact_names:
        # Some LFS versions append escaped --filename patterns again on retries.
        if tracked_filters.get(name) != b'lfs':
            git(root, 'lfs', 'track', '--filename', name)
    effective = lfs_attributes(root, [name for name, _ in lfs_files])
    if any(effective.get(name) != b'lfs' for name, _ in lfs_files):
        raise UploadError('部分大文件的有效 filter 不是 lfs，请检查子目录 .gitattributes 的覆盖规则。')
    print('暂存项目并将已有跟踪文件重新应用 LFS 规则，首次运行可能需要数分钟……', flush=True)
    git(root, 'add', '--all', '--', '.', stream=True)
    git(root, 'add', '--renormalize', '--', '.', stream=True)
    index = git(root, 'ls-files', '--stage', '-z').stdout
    index_objects = []
    for entry in index.split(b'\0'):
        if entry:
            fields = entry.split(b'\t', 1)[0].split()
            if fields[0] == b'160000':
                raise UploadError('检测到嵌套仓库/子模块，请先明确其上传方式。')
            index_objects.append(fields[1].decode('ascii'))
    check_blobs(root, index_objects, '暂存区')
    if git(root, 'diff', '--quiet', '--', '.', allowed=(0, 1)).returncode:
        raise UploadError('暂存后仍有文件变化。请等待实验写盘结束，再处理暂存区并重新运行。')
    changed = git(root, 'diff', '--cached', '--quiet', allowed=(0, 1)).returncode
    if changed:
        git(root, 'commit', '-m', args.message, stream=True)
    elif not has_head(root):
        raise UploadError('没有可提交的文件，请检查忽略规则。')
    else:
        print('没有新的文件变化，继续检查并上传现有提交。', flush=True)
    git(root, 'lfs', 'fsck', '--pointers', '--dry-run', 'HEAD', stream=True)
    print('上传 LFS 对象……', flush=True)
    git(root, 'lfs', 'push', '--all', args.remote, branch, stream=True)
    print('推送 Git 提交……', flush=True)
    git(root, 'push', '--set-upstream', args.remote, branch, stream=True)
    print('上传完成。其他电脑克隆后运行 git lfs pull 获取完整大文件。', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--project-dir', default=str(Path(__file__).resolve().parent), help='项目目录，默认脚本所在目录')
    parser.add_argument('--repo', help='GitHub 仓库地址；省略时使用已有远程地址')
    parser.add_argument('--remote', default='origin', help='远程名称，默认 origin')
    parser.add_argument('--branch', help='分支；已有提交默认当前分支，首次提交默认 main')
    parser.add_argument('--message', default='Upload project with Git LFS', help='提交说明')
    parser.add_argument('--name', help='仅为当前仓库设置 Git user.name')
    parser.add_argument('--email', help='仅为当前仓库设置 Git user.email')
    parser.add_argument('--large-mib', type=int, default=50, help='其他文件达到此大小时也使用 LFS，默认 50 MiB')
    parser.add_argument('--dry-run', action='store_true', help='仅预览，不修改项目或访问远程')
    args = parser.parse_args()
    if args.large_mib <= 0:
        parser.error('--large-mib 必须大于 0')
    try:
        upload(args)
    except (UploadError, OSError, UnicodeError) as exc:
        print('错误：' + str(exc), file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print('\n已中断。已完成的本地提交及 LFS 对象会保留，不会自动清理。', file=sys.stderr)
        return 130
    return 0


if __name__ == '__main__':
    sys.exit(main())
