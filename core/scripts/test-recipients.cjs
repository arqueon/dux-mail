const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '../../quickshell/Common/Recipients.js'), 'utf8');
const api = vm.runInNewContext(source.replace(/^\.pragma library\s*/, '') + '\n({parseRecipientList, appendSuggestion, isValidEmail, extractEmail})');
const plain = value => JSON.parse(JSON.stringify(value));

test('parses comma and semicolon lists and deduplicates valid addresses', () => {
    assert.deepEqual(
        plain(api.parseRecipientList('alice@example.org, "Bob, Jr." <bob@example.org>; alice@example.org, ')),
        { valid: ['alice@example.org', 'bob@example.org'], invalid: [] }
    );
});

test('flags note text accidentally typed in the To field as invalid', () => {
    assert.deepEqual(
        plain(api.parseRecipientList('guadalupe.delgado@udgvirtual.udg.mx, Lupita me registras en esta actividad?')),
        {
            valid: ['guadalupe.delgado@udgvirtual.udg.mx'],
            invalid: ['Lupita me registras en esta actividad?'],
        }
    );
});

test('rejects malformed addresses and header-breaking whitespace', () => {
    assert.deepEqual(
        plain(api.parseRecipientList('bad, a@localhost, @example.org, user@.org, a b@example.org, ok+tag@sub.example.mx')),
        {
            valid: ['ok+tag@sub.example.mx'],
            invalid: ['bad', 'a@localhost', '@example.org', 'user@.org', 'a b@example.org'],
        }
    );
});

test('appendSuggestion replaces the last token without leaving a trailing comma', () => {
    assert.equal(
        api.appendSuggestion('guada', 'guadalupe.delgado@udg.mx'),
        'guadalupe.delgado@udg.mx'
    );
    assert.equal(
        api.appendSuggestion('alice@example.org, bob', 'bob@example.org'),
        'alice@example.org, bob@example.org'
    );
});
