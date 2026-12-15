import io
import unittest
import zlib
from binascii import crc32
from contextlib import redirect_stdout
from copy import deepcopy
from email.message import Message
from struct import pack
from unittest.mock import MagicMock, patch
from urllib.error import HTTPError

import dj_rig_evidence as gate

SHA = 'a' * 40
NEW_SHA = 'b' * 40
MEDIA_SHA = 'c' * 40
POSTED = '2026-12-13T14:00:00Z'
OPENED = '2026-12-13T14:01:00Z'
ATTACHMENT = 'https://github.com/user-attachments/assets/01234567-0123-0123-0123-0123456789ab'
RAW = f'https://raw.githubusercontent.com/{gate.REPO}/{MEDIA_SHA}/docs/s8/captures/rig-192/decks.png'
ISSUE = f'{gate.API}/repos/{gate.REPO}/issues/192'
PR_BODY = f'Refs #192\nDJ Rig evidence: {gate.WEB}/issues/192#issuecomment-123'
BODY = f'''DJ Rig packaged evidence
Issue: #192
Head: {SHA}
Version: 0.1.0
Build: 876
Left track: Distinct first track
Right track: Distinct second track
{gate.ATTESTATION}
![DJ Rig packaged window]({RAW})'''
VERSION_PATCH = (
    '@@ -18,4 +18,4 @@\n'
    '     <string>APPL</string>\n'
    '     <key>CFBundleShortVersionString</key>\n'
    '-    <string>0.1.0</string>\n'
    '+    <string>0.5.0</string>\n'
    '     <key>CFBundleVersion</key>'
)
VERSION_FILE = {
    'filename': 'macos/DJRig/Info.plist', 'status': 'modified',
    'additions': 1, 'deletions': 1, 'changes': 2, 'patch': VERSION_PATCH,
}


def chunk(kind, data):
    return pack('>I', len(data)) + kind + data + pack('>I', crc32(kind + data))


PNG = (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', pack('>IIBBBBB', 1, 1, 8, 2, 0, 0, 0))
       + chunk(b'IDAT', zlib.compress(b'\x00\xff\x00\x00')) + chunk(b'IEND', b''))


class FixtureGitHub:
    def __init__(self):
        self.pr = {
            'number': 10, 'head': {'sha': SHA, 'repo': {'full_name': 'contributor/fork'}},
            'base': {'ref': 'main', 'sha': MEDIA_SHA}, 'created_at': OPENED,
            'body': PR_BODY, 'state': 'open', 'draft': False, 'changed_files': 1,
        }
        self.items = {10: self.pr}
        self.files = [{'filename': 'macos/DJRig/DeckView.swift'}]
        self.issue = {'url': ISSUE}
        self.comment = {
            'issue_url': ISSUE, 'node_id': 'mock-node', 'created_at': POSTED,
            'updated_at': POSTED, 'body': BODY, 'user': {'type': 'User', 'login': 'reviewer'},
            'performed_via_github_app': None,
        }
        self.edit = None
        self.minimized = False
        self.ready = []
        self.permission = 'write'
        self.statuses = {}
        self.published = []

    def pages(self, path):
        if path == 'pulls?state=open&base=main':
            return iter(deepcopy(list(self.items.values())))
        if path in {f'pulls/{number}/files' for number in self.items}:
            return iter(self.files)
        if path.startswith('commits/') and path.endswith('/statuses'):
            return iter(self.statuses.get(path.split('/')[1], []))
        raise AssertionError(path)

    def repo(self, path, payload=None):
        if path in {f'pulls/{number}' for number in self.items}:
            return deepcopy(self.items[int(path.split('/')[1])])
        if path == 'issues/192' and self.issue:
            return self.issue
        if path == 'issues/comments/123' and self.comment:
            return self.comment
        if path in {'issues/192', 'issues/comments/123'}:
            raise gate.Rejected('GitHub API could not verify the current PR or issue evidence')
        if path == 'collaborators/reviewer/permission':
            return {'permission': self.permission}
        if payload and path.startswith('statuses/'):
            sha = path.split('/')[1]
            self.published.append((sha, payload))
            self.statuses[sha] = [dict(payload, creator={'login': 'github-actions[bot]'})]
            return
        raise AssertionError(path)

    def metadata(self, node, number):
        assert node == 'mock-node' and number in self.items
        return {
            'node': {'lastEditedAt': self.edit, 'isMinimized': self.minimized, 'pullRequest': None},
            'repository': {'pullRequest': {'timelineItems': {'nodes': self.ready}}},
        }


class RequiredStatusTests(unittest.TestCase):
    def setUp(self):
        self.git = FixtureGitHub()
        self.images = []

    def run_gate(self, expected, sha=SHA, check=None):
        with redirect_stdout(io.StringIO()):
            gate.reconcile(self.git, 'https://github.com/example/actions/runs/10',
                           check or self.images.append)
        status = self.git.statuses[sha][0]
        self.assertEqual(status['context'], 'DJ Rig packaged evidence')
        self.assertEqual(status['state'], expected, status['description'])
        return status['description']

    def test_fork_head_gets_required_status_using_pinned_capture_from_different_sha(self):
        self.run_gate('success')
        self.assertEqual(self.images, [RAW])
        self.run_gate('success')
        self.assertEqual(len(self.git.published), 1, 'unchanged states should not consume API quota')

    def test_draft_signoff_becomes_green_only_after_ready(self):
        self.git.pr.update(draft=True, created_at='2026-12-13T13:00:00Z')
        self.run_gate('pending')
        self.git.pr['draft'] = False
        self.git.ready = [{'createdAt': OPENED}]
        self.run_gate('success')

    def test_ready_pr_cannot_use_evidence_posted_later(self):
        self.git.pr['created_at'] = '2026-12-13T13:00:00Z'
        self.assertIn('mark the PR ready again', self.run_gate('failure'))
        self.assertFalse(self.images)

    def test_deleting_signoff_revokes_a_green_status(self):
        self.run_gate('success')
        self.git.comment = None
        self.run_gate('failure')

    def test_edit_and_restore_still_revoke_even_if_rest_timestamps_match(self):
        self.run_gate('success')
        self.git.edit = POSTED
        self.assertIn('Edited', self.run_gate('failure'))

    def test_minimizing_signoff_revokes_green_status(self):
        self.run_gate('success')
        self.git.minimized = True
        self.assertIn('hidden', self.run_gate('failure'))

    def test_push_requires_new_evidence_on_the_new_head(self):
        self.run_gate('success')
        self.git.pr['head']['sha'] = NEW_SHA
        self.assertIn('full PR head SHA', self.run_gate('failure', NEW_SHA))

    def test_shared_head_cannot_borrow_green_from_other_pr(self):
        self.run_gate('success')
        self.git.items[11] = dict(self.git.pr, number=11, body='')
        self.assertIn('PR #11', self.run_gate('failure'))

    def test_revoking_author_write_access_invalidates_existing_signoff(self):
        self.run_gate('success')
        self.git.permission = 'triage'
        self.assertIn('write access', self.run_gate('failure'))

    def test_a_bot_is_not_a_trusted_human(self):
        self.git.comment['user']['type'] = 'Bot'
        self.assertIn('trusted human', self.run_gate('failure'))

    def test_pr_thread_or_unrelated_issue_cannot_supply_signoff(self):
        self.git.comment['issue_url'] = ISSUE.replace('192', '175')
        self.assertIn('referenced issue', self.run_gate('failure'))
        self.git.comment['issue_url'] = ISSUE
        self.git.issue['pull_request'] = {}
        self.assertIn('not a PR', self.run_gate('failure'))

    def test_losing_issue_link_revokes_green(self):
        self.run_gate('success')
        self.git.pr['body'] = PR_BODY.replace('Refs #192', 'Refs #175')
        self.assertIn('same issue', self.run_gate('failure'))

    def test_unavailable_or_replaced_image_revokes_green(self):
        self.run_gate('success')

        def not_a_png(_):
            raise gate.Rejected('Screenshot PNG could not be downloaded anonymously')

        self.assertIn('downloaded anonymously', self.run_gate('failure', check=not_a_png))

    def test_packaging_deletion_or_rename_cannot_skip_evidence(self):
        self.git.pr['body'] = ''
        for file in ('docs/s8/app-build.sh', 'docs/s8/rig-djaykit-requirements.txt',
                     'macos/Package.swift', 'Cargo.lock', '.github/workflows/dj-rig-release.yaml',
                     'docs/s8/mappings/Kontrol S8 Bridge r20.djayMidiMapping',
                     'docs/s8/rig-install.sh', 'docs/s8/rig-smoke.sh'):
            with self.subTest(file=file):
                self.git.files = [{'filename': 'README.md', 'previous_filename': file}]
                self.assertIn('issue comment', self.run_gate('failure'))

    def test_docs_media_and_unrelated_app_changes_pass_without_evidence(self):
        self.git.pr.update(body='', changed_files=5)
        self.git.files = [{'filename': path} for path in (
            'docs/s8/captures/rig-192/a.png', 'docs/s8/app.md', 'macos/S4BridgeApp.swift',
            'macos/DJRigTests/RigFeedTests.swift', '.github/workflows/dj-rig-packaged-evidence.yml',
        )]
        self.assertIn('Not applicable', self.run_gate('success'))
        self.assertFalse(self.images)

    def test_incomplete_changed_file_list_cannot_become_out_of_scope(self):
        self.git.files = [{'filename': 'README.md'}]
        self.git.pr['changed_files'] = 2
        self.assertIn('complete changed-file list', self.run_gate('failure'))

    def test_version_only_change_allows_unrelated_paths(self):
        self.git.pr.update(body='', changed_files=4)
        self.git.files = [
            {'filename': 'CHANGELOG.md'},
            VERSION_FILE,
            {'filename': 'macos/DJRig/release.md'},
            {'filename': 'docs/s8/release.md', 'previous_filename': 'README.md'},
        ]
        self.assertIn('only the DJ Rig bundle version changed', self.run_gate('success'))
        self.assertFalse(self.images)

    def test_version_bump_cannot_exempt_other_app_or_packaging_changes(self):
        self.git.pr.update(body='', changed_files=2)
        for file in (
            {'filename': 'macos/DJRig/DeckView.swift'},
            {'filename': 'src/s8/bridge.rs'},
            {'filename': '.github/workflows/dj-rig-release.yml'},
            {'filename': 'mise.toml'},
            {'filename': 'notes.md', 'previous_filename': 'docs/s8/app-build.sh'},
            {'filename': 'docs/s8/app-build.sh', 'previous_filename': 'notes.md'},
        ):
            with self.subTest(file=file):
                self.git.files = [VERSION_FILE, file]
                self.assertIn('issue comment', self.run_gate('failure'))
                self.git.files.reverse()
                self.assertIn('issue comment', self.run_gate('failure'))

    def test_incomplete_unrelated_file_metadata_cannot_hide_an_in_scope_rename(self):
        self.git.pr.update(body='', changed_files=2)
        for file in ({}, {'filename': 'README.md', 'status': 'renamed'}):
            with self.subTest(file=file):
                self.git.files = [VERSION_FILE, file]
                self.assertIn('incomplete changed-file metadata', self.run_gate('failure'))

    def test_only_exact_modified_plist_is_eligible(self):
        self.git.pr['body'] = ''
        for changes in (
            {'status': 'added'},
            {'status': 'removed'},
            {'status': 'renamed', 'previous_filename': 'elsewhere.plist'},
            {'previous_filename': 'elsewhere.plist'},
            {'filename': 'macos/DJRig/Info.plist.backup'},
            {'filename': 'readme.md', 'previous_filename': 'macos/DJRig/Info.plist'},
        ):
            with self.subTest(changes=changes):
                self.git.files = [dict(VERSION_FILE, **changes)]
                self.assertIn('issue comment', self.run_gate('failure'))

    def test_incomplete_or_inconsistent_version_metadata_requires_evidence(self):
        self.git.pr['body'] = ''
        for field in ('status', 'patch', 'changes', 'additions', 'deletions'):
            with self.subTest(field=field):
                file = dict(VERSION_FILE)
                del file[field]
                self.git.files = [file]
                self.assertIn('issue comment', self.run_gate('failure'))
        for changes in ({'changes': 3}, {'additions': 2}, {'deletions': True}):
            with self.subTest(changes=changes):
                self.git.files = [dict(VERSION_FILE, **changes)]
                self.assertIn('issue comment', self.run_gate('failure'))

    def test_version_patch_must_replace_only_the_numeric_value_after_its_key(self):
        self.git.pr['body'] = ''
        for patch_text in (
            VERSION_PATCH.replace('CFBundleShortVersionString', 'CFBundleVersion'),
            VERSION_PATCH.replace('     <key>CFBundleShortVersionString</key>',
                                  '-    <key>CFBundleShortVersionString</key>'),
            VERSION_PATCH.replace('-    <string>0.1.0</string>',
                                  '     <!-- not immediately after the key -->\n'
                                  '-    <string>0.1.0</string>').replace(',4', ',5'),
            VERSION_PATCH.replace('0.5.0', '0.5.0-beta.1'),
            VERSION_PATCH.replace('0.5.0', '0.1.0'),
            VERSION_PATCH.replace('+    ', '+  '),
            VERSION_PATCH.rsplit('\n', 1)[0],
            VERSION_PATCH.replace('+18,4', '+18,5'),
            VERSION_PATCH + '\n@@ -40 +40 @@\n-    <string>1</string>\n+    <string>2</string>',
        ):
            with self.subTest(patch_text=patch_text):
                self.git.files = [dict(VERSION_FILE, patch=patch_text)]
                self.assertIn('issue comment', self.run_gate('failure'))


class AttestationTests(unittest.TestCase):
    def test_accepts_github_attachment_and_exact_build_metadata(self):
        self.assertEqual(gate.parse_attestation(BODY.replace(RAW, ATTACHMENT), '192', SHA), ATTACHMENT)

    def test_rejects_replay_mislabeled_decks_bad_metadata_and_fake_embeds(self):
        tests = (
            BODY.replace(gate.ATTESTATION, 'This is a replay.'),
            BODY.replace('Distinct second track', '  DISTINCT first track'),
            BODY.replace('Build: 876', 'Build: dev'),
            BODY.replace('Version: 0.1.0', 'Version: 0.1.0-dev'),
            BODY.replace('![', '['),
            '```\n' + BODY + '\n```',
            BODY.replace(MEDIA_SHA, 'main'),
            BODY.replace(gate.REPO, 'contributor/fork'),
            BODY.replace(RAW, 'https://example.org/image.png'),
        )
        for body in tests:
            with self.subTest(body=body), self.assertRaises(gate.Rejected):
                gate.parse_attestation(body, '192', SHA)

    def test_png_rejects_error_pages_truncation_invalid_crc_and_oversize(self):
        self.assertTrue(gate.valid_png(PNG))
        self.assertFalse(gate.valid_png(PNG[:-1]))
        self.assertFalse(gate.valid_png(PNG[:-1] + b'\x00'))
        self.assertFalse(gate.valid_png(b'<html>Not Found</html>'))
        with patch.object(gate, 'MAX_IMAGE_BYTES', len(PNG) - 1):
            self.assertFalse(gate.valid_png(PNG))

    def test_attachment_download_is_anonymous_and_redirect_is_allowlisted(self):
        headers = Message()
        headers['Content-Type'] = 'image/png'
        allowed = 'https://private-user-images.githubusercontent.com/path?signature=example'
        opener = MagicMock()
        result = opener.open.return_value
        result.status = 200
        result.headers = headers
        result.read.return_value = PNG
        for target in (allowed, 'https://api.github.com/repos/secret', 'http://localhost/image.png'):
            with self.subTest(target=target), patch.object(gate, 'build_opener', return_value=opener):
                opener.reset_mock()
                redirect_headers = Message()
                redirect_headers['Location'] = target
                redirect = HTTPError(ATTACHMENT, 302, '', redirect_headers, io.BytesIO())
                opener.open.side_effect = [redirect, opener.open.return_value]
                if target == allowed:
                    gate.check_image(ATTACHMENT)
                    self.assertEqual([call.args[0] for call in opener.open.call_args_list],
                                     [ATTACHMENT, allowed])
                else:
                    with self.assertRaises(gate.Rejected):
                        gate.check_image(ATTACHMENT)
                    self.assertEqual(opener.open.call_count, 1)
                self.assertTrue(all(call.kwargs == {'timeout': 15}
                                    for call in opener.open.call_args_list))
