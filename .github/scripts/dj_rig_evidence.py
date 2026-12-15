"""Validate DJ Rig issue attestations and reconcile the required head status."""

import json
import os
import re
import sys
import unicodedata
from binascii import crc32
from collections import defaultdict
from datetime import datetime
from struct import unpack_from
from urllib.error import URLError
from urllib.parse import quote, urljoin, urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

REPO = 'gootecks/S8-DJAY-BRIDGE'
STATUS = 'DJ Rig packaged evidence'
API = 'https://api.github.com'
WEB = 'https://github.com/' + REPO
SHA = r'[0-9a-f]{40}'
ISSUE = r'[1-9][0-9]*'
ATTESTATION = (
    'I verified the actual packaged DJ Rig window for this issue and head, '
    'with distinct tracks loaded in live djay, not replay or fixtures.'
)
ATTACHMENT = re.compile(
    r'https://github\.com/user-attachments/assets/'
    r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}'
)
RAW_IMAGE = re.compile(
    rf'https://raw\.githubusercontent\.com/{re.escape(REPO)}/{SHA}/docs/s8/captures/'
    r'(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-][A-Za-z0-9_.-]*\.png'
)
ATTACHMENT_HOSTS = {
    'private-user-images.githubusercontent.com',
    'user-images.githubusercontent.com',
    'github-production-user-asset-6210df.s3.amazonaws.com',
}
MAX_IMAGE_BYTES = 10 * 1024 * 1024

# These files produce the app bundle or one of its executables/resources.
SCOPE_PATHS = {
    'Cargo.toml', 'Cargo.lock', 'build.rs', 'rust-toolchain', 'rust-toolchain.toml',
    'mise.toml', 'macos/Package.swift', 'macos/S8App/AgentControl.swift',
    'macos/Assets/AppIcon.png', 'docs/s8/app-build.sh',
    'docs/s8/fixtures/panel-views/decks/10-deck.json',
}
SCOPE_PREFIXES = (
    'macos/DJRig/', 'macos/S8Views/', 'src/', '.cargo/',
    'docs/s8/rig-djaykit', 'docs/s8/rig-install', 'docs/s8/rig-smoke', 'docs/s8/mappings/',
)
PACKAGING_WORKFLOW = re.compile(
    r'\.github/workflows/(?:dj-rig|rig|s8)-(?:package|packaging|release)'
    r'(?:-[A-Za-z0-9_-]+)?\.ya?ml'
)
VERSION_KEY = re.compile(r' [ \t]*<key>CFBundleShortVersionString</key>[ \t]*')
VERSION_LINE = re.compile(r'([ \t]*<string>)([0-9]+(?:\.[0-9]+){2})(</string>[ \t]*)')
SINGLE_HUNK = re.compile(r'@@ -([1-9][0-9]*),([1-9][0-9]*) \+\1,\2 @@(?: .*)?')

METADATA = '''
query Evidence($comment: ID!, $owner: String!, $repo: String!, $pr: Int!) {
  node(id: $comment) {
    ... on IssueComment { lastEditedAt isMinimized pullRequest { number } }
  }
  repository(owner: $owner, name: $repo) {
    pullRequest(number: $pr) {
      timelineItems(last: 1, itemTypes: [READY_FOR_REVIEW_EVENT]) {
        nodes { ... on ReadyForReviewEvent { createdAt } }
      }
    }
  }
}
'''


class Rejected(Exception):
    """A safe, actionable status description, never raw API or PR text."""


def in_scope(file):
    filename, previous = file.get('filename'), file.get('previous_filename')
    if not filename or (file.get('status') == 'renamed' and not previous):
        raise Rejected('GitHub returned incomplete changed-file metadata')
    return any(
        path in SCOPE_PATHS or PACKAGING_WORKFLOW.fullmatch(path)
        or (not path.endswith('.md') and path.startswith(SCOPE_PREFIXES))
        for path in (filename, previous)
        if path is not None
    )


def version_only(file):
    if (file['filename'] != 'macos/DJRig/Info.plist' or file.get('status') != 'modified'
            or 'previous_filename' in file):
        return False
    for field, count in (('additions', 1), ('deletions', 1), ('changes', 2)):
        actual = file.get(field)
        if type(actual) is not int or actual != count:
            return False
    patch = file.get('patch')
    if not isinstance(patch, str):
        return False

    # Require a complete single hunk with one replacement and its unchanged key.
    header, _, body = patch.partition('\n')
    hunk = SINGLE_HUNK.fullmatch(header)
    lines = body.removesuffix('\n').split('\n')
    if not hunk or hunk[2] != str(len(lines) - 1):
        return False
    changed = [i for i, line in enumerate(lines) if not line.startswith(' ')]
    if len(changed) != 2:
        return False
    removed, added = changed
    if (removed == 0 or added != removed + 1 or not VERSION_KEY.fullmatch(lines[removed - 1])
            or not lines[removed].startswith('-') or not lines[added].startswith('+')):
        return False
    old = VERSION_LINE.fullmatch(lines[removed][1:])
    new = VERSION_LINE.fullmatch(lines[added][1:])
    return bool(old and new and old[1] == new[1] and old[2] != new[2] and old[3] == new[3])


def evidence_reference(body):
    prefix = 'DJ Rig evidence:'
    entries = [line.strip() for line in body.splitlines() if line.strip().startswith(prefix)]
    match = re.fullmatch(
        rf'{prefix} {re.escape(WEB)}/issues/({ISSUE})#issuecomment-({ISSUE})',
        entries[0] if len(entries) == 1 else '',
    )
    if not match:
        raise Rejected('Link exactly one same-repo issue comment in the PR body')
    issue, comment = match.groups()
    if not re.search(rf'(?im)^(?:refs|closes) #{issue}\s*$', body):
        raise Rejected('Add Refs or Closes for the same issue in the PR body')
    return issue, comment


def parse_attestation(body, issue, sha):
    lines = [line.strip() for line in body.splitlines() if line.strip()]
    if len(lines) != 9 or lines[0] != STATUS or lines[7] != ATTESTATION:
        raise Rejected('Post the exact DJ Rig packaged evidence template')
    if lines[1] != f'Issue: #{issue}' or lines[2] != f'Head: {sha}':
        raise Rejected('Signoff must name this issue and current full PR head SHA')
    if not re.fullmatch(r'Version: [0-9]+\.[0-9]+\.[0-9]+', lines[3]):
        raise Rejected('Include the packaged app version')
    if not re.fullmatch(r'Build: [1-9][0-9]*', lines[4]):
        raise Rejected('Include the positive numeric packaged app build')
    titles = []
    for label, line in zip(('Left track: ', 'Right track: '), lines[5:7]):
        if not line.startswith(label):
            raise Rejected('Name the visible left and right tracks')
        title = unicodedata.normalize('NFKC', line[len(label):]).casefold()
        titles.append(' '.join(title.split()))
    if not all(titles) or titles[0] == titles[1]:
        raise Rejected('Left and right track titles must be distinct')
    image = re.fullmatch(r'!\[DJ Rig packaged window\]\(([^\s()]+)\)', lines[8])
    if not image or not (ATTACHMENT.fullmatch(image[1]) or RAW_IMAGE.fullmatch(image[1])):
        raise Rejected('Embed a GitHub-uploaded PNG or a same-repo SHA-pinned capture PNG')
    return image[1]


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def valid_png(data):
    # Validate the complete container without decoding pixels or inflating IDAT.
    if not data.startswith(b'\x89PNG\r\n\x1a\n') or len(data) > MAX_IMAGE_BYTES:
        return False
    offset = 8
    idat = False
    view = memoryview(data)
    while offset + 12 <= len(data):
        size, kind = unpack_from('>I4s', data, offset)
        payload = offset + 8
        end = payload + size
        if end + 4 > len(data):
            return False
        if crc32(view[offset + 4:end]) != unpack_from('>I', data, end)[0]:
            return False
        if offset == 8:
            if kind != b'IHDR' or size != 13 or not all(unpack_from('>II', data, payload)):
                return False
        elif kind == b'IDAT' and size:
            idat = True
        elif kind == b'IEND':
            return idat and size == 0 and end + 4 == len(data)
        offset = end + 4
    return False


def check_image(url):
    if not (ATTACHMENT.fullmatch(url) or RAW_IMAGE.fullmatch(url)):
        raise Rejected('Screenshot URL is not allowed')
    allow_redirect = bool(ATTACHMENT.fullmatch(url))
    opener = build_opener(NoRedirect())
    try:
        try:
            response = opener.open(url, timeout=15)
        except URLError as error:
            if not allow_redirect or getattr(error, 'code', None) not in (301, 302, 303, 307, 308):
                raise
            with error:
                target = urljoin(url, error.headers.get('Location', ''))
            parsed = urlsplit(target)
            if parsed.scheme != 'https' or parsed.netloc not in ATTACHMENT_HOSTS:
                raise Rejected('Screenshot redirect is not a trusted GitHub asset host') from None
            response = opener.open(target, timeout=15)
        with response:
            if response.status != 200 or response.headers.get_content_type() not in (
                'image/png', 'application/octet-stream',
            ) or not valid_png(response.read(MAX_IMAGE_BYTES + 1)):
                raise Rejected('Screenshot must be a complete PNG no larger than 10 MiB')
    except (OSError, ValueError):
        raise Rejected('Screenshot PNG could not be downloaded anonymously') from None


class GitHub:
    def __init__(self, token):
        self.token = token
        self.opener = build_opener(NoRedirect())

    def request(self, path, payload=None):
        headers = {
            'Authorization': f'Bearer {self.token}',
            'Accept': 'application/vnd.github+json',
            'Content-Type': 'application/json',
            'X-GitHub-Api-Version': '2022-11-28',
        }
        data = None if payload is None else json.dumps(payload).encode()
        try:
            with self.opener.open(Request(API + path, data, headers), timeout=20) as response:
                return json.load(response)
        except (OSError, ValueError):
            # HTTP errors can contain credentials or untrusted text; never echo them.
            raise Rejected('GitHub API could not verify the current PR or issue evidence') from None

    def repo(self, path, payload=None):
        return self.request(f'/repos/{REPO}/{path}', payload)

    def pages(self, path):
        separator = '&' if '?' in path else '?'
        for page in range(1, 101):
            batch = self.repo(f'{path}{separator}per_page=100&page={page}')
            yield from batch
            if len(batch) < 100:
                return
        raise Rejected('GitHub pagination exceeded the safety limit')

    def metadata(self, node_id, number):
        owner, repo = REPO.split('/')
        result = self.request('/graphql', {
            'query': METADATA,
            'variables': {'comment': node_id, 'owner': owner, 'repo': repo, 'pr': number},
        })
        if 'errors' in result:
            raise Rejected('GitHub could not verify comment edit and readiness history')
        return result['data']


def snapshot(pr):
    return (
        pr['head']['sha'], pr['base']['sha'], pr['base']['ref'],
        pr['state'], pr['draft'], pr['body'],
    )


def utc(value):
    return datetime.fromisoformat(value.replace('Z', '+00:00'))


def validate(gh, pr, image_check):
    number = pr['number']
    sha = pr['head']['sha']
    files = list(gh.pages(f'pulls/{number}/files'))
    if len(files) != pr['changed_files'] or len(files) >= 3000:
        raise Rejected('GitHub did not provide a complete changed-file list')
    scoped = filter(in_scope, files)
    first = next(scoped, None)
    if first is None:
        return 'success', 'Not applicable: no DJ Rig app or packaging inputs changed'
    if version_only(first) and next(scoped, None) is None:
        return 'success', 'Not applicable: only the DJ Rig bundle version changed in app inputs'

    issue, comment_id = evidence_reference(pr['body'] or '')
    issue_url = f'{API}/repos/{REPO}/issues/{issue}'
    item = gh.repo(f'issues/{issue}')
    if item['url'] != issue_url or 'pull_request' in item:
        raise Rejected('The evidence must live on the linked issue, not a PR')
    comment = gh.repo(f'issues/comments/{comment_id}')
    if comment['issue_url'] != issue_url:
        raise Rejected('The linked comment is not on the referenced issue')
    author = comment.get('user') or {}
    if author.get('type') != 'User' or comment.get('performed_via_github_app') is not None:
        raise Rejected('Signoff must come directly from a trusted human')
    login = quote(author['login'], safe='')
    permission = gh.repo(f'collaborators/{login}/permission')['permission']
    if permission not in {'write', 'maintain', 'admin'}:
        raise Rejected('Signoff author must currently have repository write access')
    if comment['updated_at'] != comment['created_at']:
        raise Rejected('Edited signoff: post a new issue comment and update the PR link')
    image = parse_attestation(comment['body'], issue, sha)
    data = gh.metadata(comment['node_id'], number)
    meta = data['node']
    if not meta or meta['lastEditedAt'] is not None or meta['isMinimized'] or meta['pullRequest']:
        raise Rejected('Edited, deleted or hidden signoff: post a new issue comment')
    if not pr['draft']:
        ready = data['repository']['pullRequest']['timelineItems']['nodes']
        cutoff = ready[0]['createdAt'] if ready else pr['created_at']
        if utc(comment['created_at']) >= utc(cutoff):
            raise Rejected('Post signoff while draft, then mark the PR ready again')
    image_check(image)
    if pr['draft']:
        return 'pending', f'PR #{number}: evidence verified; mark ready to finish'
    return 'success', f'PR #{number}: live packaged evidence verified on issue #{issue}'


def validate_current(gh, listed, image_check):
    number = listed['number']
    try:
        pr = gh.repo(f'pulls/{number}')
        if snapshot(pr) != snapshot(listed):
            raise Rejected('PR changed during reconciliation; wait for its next verification')
        decision = validate(gh, pr, image_check)
        if snapshot(gh.repo(f'pulls/{number}')) != snapshot(pr):
            raise Rejected('PR changed during reconciliation; wait for its next verification')
        return decision
    except Rejected as error:
        return 'failure', f'PR #{number}: {error}'
    except (KeyError, TypeError, ValueError, IndexError):
        return 'failure', f'PR #{number}: GitHub returned incomplete evidence metadata'


def reconcile(gh, run_url, image_check=check_image):
    prs = list(gh.pages('pulls?state=open&base=main'))
    by_sha = defaultdict(list)
    for pr in prs:
        sha = pr['head']['sha']
        if not re.fullmatch(SHA, sha):
            raise Rejected('GitHub returned a malformed pull request head SHA')
        by_sha[sha].append(pr)

    priority = {'failure': 0, 'pending': 1, 'success': 2}
    publish_failed = False
    for sha, group in by_sha.items():
        # Commit statuses are shared by PRs with the same head. No PR in the
        # group can clear another PR's failure just by reusing its commit.
        state, description = min(
            (validate_current(gh, pr, image_check) for pr in group),
            key=lambda decision: priority[decision[0]],
        )
        print(f'{sha}: {state}: {description}', flush=True)
        try:
            latest = next((
                status for status in gh.pages(f'commits/{sha}/statuses')
                if status['context'] == STATUS
            ), None)
        except Rejected:
            # Losing the quota optimization must not prevent revoking an old success.
            latest = None
        if (
            latest and latest['state'] == state and latest['description'] == description
            and (latest.get('creator') or {}).get('login') == 'github-actions[bot]'
        ):
            continue
        try:
            gh.repo(f'statuses/{sha}', {
                'state': state, 'context': STATUS, 'description': description,
                'target_url': run_url,
            })
        except Rejected:
            # Continue reconciling other heads; make delivery failures visible.
            print(f'{sha}: unable to publish the required status', file=sys.stderr)
            publish_failed = True
    if publish_failed:
        raise Rejected('Could not publish every required status')


def main():
    if os.environ.get('GITHUB_REPOSITORY') != REPO or os.environ.get('GITHUB_REF') != 'refs/heads/main':
        raise Rejected('Run this gate only from the trusted repository main branch')
    run = os.environ['GITHUB_RUN_ID']
    if not run.isascii() or not run.isdecimal():
        raise Rejected('Invalid GitHub Actions run ID')
    reconcile(GitHub(os.environ['GH_TOKEN']), f'{WEB}/actions/runs/{run}')


if __name__ == '__main__':
    try:
        main()
    except Rejected as error:
        sys.exit(str(error))
