const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const source = fs.readFileSync(path.join(__dirname, '../../quickshell/Common/AttachInput.js'), 'utf8');
const api = vm.runInNewContext(source.replace(/^\.pragma library\s*/, '') + '\n({localPath, droppedFiles, pasteWantsAttach})');
const plain = value => JSON.parse(JSON.stringify(value));

test('dropped file URLs become decoded local paths and web links are counted as skipped', () => {
    assert.deepEqual(plain(api.droppedFiles([
        'file:///home/me/Informe%20final.pdf',
        'file://localhost/home/me/a.png',
        'https://example.org/b.png',
        'file:///home/me/Informe%20final.pdf',
        'file://otherhost/c.txt',
    ])), { paths: ['/home/me/Informe final.pdf', '/home/me/a.png'], skipped: 2 });
    assert.deepEqual(plain(api.droppedFiles([])), { paths: [], skipped: 0 });
    assert.deepEqual(plain(api.droppedFiles(null)), { paths: [], skipped: 0 });
});

test('a bad percent escape is skipped instead of throwing', () => {
    assert.equal(api.localPath('file:///home/me/%E0%A4%A.txt'), '');
});

test('Ctrl+V attaches for an empty clipboard or a list of files', () => {
    assert.equal(api.pasteWantsAttach(''), true);
    assert.equal(api.pasteWantsAttach(undefined), true);
    assert.equal(api.pasteWantsAttach('/home/me/a.pdf\n/home/me/b.png\n'), true);
    assert.equal(api.pasteWantsAttach('copy\nfile:///home/me/a.pdf\r\n'), true);
});

test('Ctrl+V pastes ordinary text, including text that mentions a path', () => {
    assert.equal(api.pasteWantsAttach('Hola, te mando el informe'), false);
    assert.equal(api.pasteWantsAttach('see /home/me/a.pdf'), false);
    assert.equal(api.pasteWantsAttach('/home/me/a.pdf\nand this line'), false);
    assert.equal(api.pasteWantsAttach('https://example.org'), false);
});
