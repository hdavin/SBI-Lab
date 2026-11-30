"""Offline integration checks: Git/LFS operations use temporary local repositories only."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / 'upload_github_lfs.py'


def run(root, *args, env=None):
    return subprocess.run(args, cwd=root, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                          env=env or os.environ.copy())


@unittest.skipUnless(shutil.which('git'), 'Git is required')
class UploadTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='lfs-uploader-test-')
        self.root = Path(self.tmp.name)
        self.project = self.root / '项目 with spaces'
        self.project.mkdir()
        self.remote = self.root / 'remote.git'
        self.assertEqual(run(self.root, 'git', 'init', '--bare', str(self.remote)).returncode, 0)

    def tearDown(self):
        self.tmp.cleanup()

    def upload(self, *args):
        return run(self.root, sys.executable, '-B', str(SCRIPT), '--project-dir',
                   str(self.project), *args)

    def checked(self, result):
        self.assertEqual(result.returncode, 0,
                         result.stdout.decode('utf-8', 'replace') + result.stderr.decode('utf-8', 'replace'))
        return result.stdout.decode('utf-8', 'replace').strip()

    def initialize(self):
        self.checked(run(self.project, 'git', 'init'))
        self.checked(run(self.project, 'git', 'config', 'user.name', 'Offline Test'))
        self.checked(run(self.project, 'git', 'config', 'user.email', 'offline@example.invalid'))

    def test_preview_never_initializes_project_or_contacts_remote(self):
        (self.project / 'main.m').write_text('disp(1);\n')
        before = hashlib.sha256((self.project / 'main.m').read_bytes()).hexdigest()
        self.checked(self.upload('--repo', 'https://offline.invalid/no-network.git', '--dry-run'))
        self.assertEqual(before, hashlib.sha256((self.project / 'main.m').read_bytes()).hexdigest())
        self.assertEqual(sorted(p.name for p in self.project.iterdir()), ['main.m'])

    def test_preview_preserves_existing_unborn_branch_and_index(self):
        self.initialize()
        self.checked(run(self.project, 'git', 'symbolic-ref', 'HEAD', 'refs/heads/master'))
        self.checked(run(self.project, 'git', 'remote', 'add', 'origin', self.remote.as_uri()))
        before = (self.project / '.git/config').read_bytes()
        self.checked(self.upload('--dry-run'))
        self.assertEqual(before, (self.project / '.git/config').read_bytes())
        self.assertEqual(self.checked(run(self.project, 'git', 'symbolic-ref', '--short', 'HEAD')), 'master')
        self.assertFalse((self.project / '.gitattributes').exists())

    def test_preexisting_index_is_not_committed_or_reset(self):
        self.initialize()
        (self.project / 'keep.txt').write_text('keep staged')
        self.checked(run(self.project, 'git', 'add', 'keep.txt'))
        before = (self.project / '.git/index').read_bytes()
        result = self.upload('--repo', self.remote.as_uri())
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('暂存区已有内容', result.stderr.decode('utf-8', 'replace'))
        self.assertEqual(before, (self.project / '.git/index').read_bytes())

    def test_existing_remote_and_distinct_push_url_are_preserved(self):
        self.initialize()
        self.checked(run(self.project, 'git', 'remote', 'add', 'origin', self.remote.as_uri()))
        before = (self.project / '.git/config').read_bytes()
        result = self.upload('--repo', (self.root / 'other.git').as_uri(), '--dry-run')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(before, (self.project / '.git/config').read_bytes())
        self.checked(run(self.project, 'git', 'remote', 'set-url', '--push', 'origin',
                         (self.root / 'elsewhere.git').as_uri()))
        before = (self.project / '.git/config').read_bytes()
        result = self.upload('--dry-run')
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(before, (self.project / '.git/config').read_bytes())

    def test_remote_with_history_rejects_unrelated_first_upload(self):
        other = self.root / 'existing'
        other.mkdir()
        self.checked(run(other, 'git', 'init'))
        self.checked(run(other, 'git', 'config', 'user.name', 'Offline Test'))
        self.checked(run(other, 'git', 'config', 'user.email', 'offline@example.invalid'))
        (other / 'README.md').write_text('remote history')
        self.checked(run(other, 'git', 'add', '.'))
        self.checked(run(other, 'git', 'commit', '-m', 'existing'))
        self.checked(run(other, 'git', 'push', str(self.remote), 'HEAD:refs/heads/main'))
        (self.project / 'main.m').write_text('disp(1);')
        result = self.upload('--repo', self.remote.as_uri(), '--name', 'Offline Test',
                             '--email', 'offline@example.invalid')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('远程仓库已有提交', result.stderr.decode('utf-8', 'replace'))
        self.assertFalse((self.project / '.git').exists())

    def test_tracked_and_historical_private_paths_are_not_hidden_by_preview(self):
        self.initialize()
        self.checked(run(self.project, 'git', 'remote', 'add', 'origin', self.remote.as_uri()))
        (self.project / '.env').write_text('PRIVATE=fixture')
        self.checked(run(self.project, 'git', 'add', '.env'))
        self.checked(run(self.project, 'git', 'commit', '-m', 'private fixture'))
        result = self.upload('--dry-run')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Git 已跟踪', result.stderr.decode('utf-8', 'replace'))
        self.checked(run(self.project, 'git', 'rm', '.env'))
        self.checked(run(self.project, 'git', 'commit', '-m', 'delete fixture'))
        result = self.upload('--dry-run')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('历史中包含', result.stderr.decode('utf-8', 'replace'))

    def test_custom_lfs_endpoint_is_not_contacted(self):
        self.initialize()
        self.checked(run(self.project, 'git', 'remote', 'add', 'origin', self.remote.as_uri()))
        self.checked(run(self.project, 'git', 'config', 'lfs.url', 'https://offline.invalid/lfs'))
        before = (self.project / '.git/config').read_bytes()
        result = self.upload('--dry-run')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('自定义 LFS 服务地址', result.stderr.decode('utf-8', 'replace'))
        self.assertEqual(before, (self.project / '.git/config').read_bytes())

    def test_lfs_roundtrip_repeated_upload_and_incremental_update(self):
        if run(self.root, 'git', 'lfs', 'version').returncode:
            self.skipTest('Git LFS is required')
        (self.project / 'main.m').write_text('disp(1);\n')
        data = b'MATLAB fixture\0' * 100
        (self.project / 'data [1].MAT').write_bytes(data)
        (self.project / 'table.csv').write_text('a,b\n1,2\n')
        (self.project / 'large unknown [1].raw').write_bytes(b'X' * (1024 * 1024 + 1))
        (self.project / '.gitignore').write_text('private.txt\n')
        (self.project / 'private.txt').write_text('must stay local')
        (self.project / '.env').write_text('must stay local')
        (self.project / '.env.example').write_text('EXAMPLE=\n')
        (self.project / 'runtime').mkdir()
        (self.project / 'runtime/accounts.sqlite').write_text('must stay local')
        args = ['--repo', self.remote.as_uri(), '--name', 'Offline Test',
                '--email', 'offline@example.invalid', '--large-mib', '1']
        self.checked(self.upload(*args))
        first = self.checked(run(self.project, 'git', 'rev-parse', 'HEAD'))
        tracked = self.checked(run(self.project, 'git', 'ls-files')).splitlines()
        self.assertIn('main.m', tracked)
        self.assertIn('.env.example', tracked)
        self.assertNotIn('private.txt', tracked)
        self.assertNotIn('.env', tracked)
        self.assertNotIn('runtime/accounts.sqlite', tracked)
        for name in ['data [1].MAT', 'table.csv', 'large unknown [1].raw']:
            pointer = self.checked(run(self.project, 'git', 'show', 'HEAD:' + name))
            self.assertTrue(pointer.startswith('version https://git-lfs.github.com/spec/v1'))
        self.checked(self.upload('--large-mib', '1'))
        self.assertEqual(first, self.checked(run(self.project, 'git', 'rev-parse', 'HEAD')))
        (self.project / 'table.csv').write_text('a,b\n3,4\n')
        self.checked(self.upload('--large-mib', '1'))
        self.assertNotEqual(first, self.checked(run(self.project, 'git', 'rev-parse', 'HEAD')))
        self.checked(run(self.root, 'git', '--git-dir=' + str(self.remote),
                         'symbolic-ref', 'HEAD', 'refs/heads/main'))
        clone = self.root / 'clone'
        env = os.environ.copy()
        env['GIT_LFS_SKIP_SMUDGE'] = '1'
        self.checked(run(self.root, 'git', 'clone', str(self.remote), str(clone), env=env))
        self.assertTrue((clone / 'data [1].MAT').read_bytes().startswith(b'version '))
        self.checked(run(clone, 'git', 'lfs', 'pull'))
        self.assertEqual((clone / 'data [1].MAT').read_bytes(), data)
        self.assertEqual((clone / 'table.csv').read_text(), 'a,b\n3,4\n')
        self.assertEqual((clone / 'large unknown [1].raw').stat().st_size, 1024 * 1024 + 1)


if __name__ == '__main__':
    unittest.main()
