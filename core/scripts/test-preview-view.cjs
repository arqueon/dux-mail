const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');

const source = fs.readFileSync(path.join(__dirname, '../../quickshell/Common/PreviewView.js'), 'utf8');
const pv = vm.runInNewContext(
    source.replace(/^\.pragma library\s*/, '') +
    '\n({kindFor, canZoom, cleanSelectedText, rowToTSV, tableToTSV, blocksToPlainText, slideToPlainText, slidesToPlainText, runsToRichText, decodeWidth, anchorTarget})'
);

test('cleanSelectedText strips zero-width soft breaks and normalizes Qt paragraph separators', () => {
    assert.equal(pv.cleanSelectedText('https://exam\u200bple.org/a\u2029next line'), 'https://example.org/a\nnext line');
    assert.equal(pv.cleanSelectedText('first line\u2028second line'), 'first line\nsecond line');
});

test('tableToTSV exports headers and rows cleanly for spreadsheets', () => {
    const tsv = pv.tableToTSV(
        [{name: 'Name'}, {name: ''}],
        [['Ada\tL.', '10\n20'], ['Bob', '30']],
        'Column'
    );
    assert.equal(tsv, 'Name\tColumn 2\nAda L.\t10 20\nBob\t30');
    assert.equal(pv.rowToTSV(['a\tb', 'c\nd']), 'a b\tc d');
});

test('blocksToPlainText flattens headings, lists, blockquotes, code, and tables', () => {
    const out = pv.blocksToPlainText([
        {type: 'heading', level: 1, runs: [{text: 'Title'}]},
        {type: 'paragraph', runs: [{text: 'Hello '}, {text: 'world', bold: true}]},
        {type: 'blockquote', runs: [{text: 'Quote\nline 2'}]},
        {type: 'code', text: 'x := 1'},
        {type: 'list', items: [
            {depth: 0, checked: true, runs: [{text: 'Done'}]},
            {depth: 1, checked: false, runs: [{text: 'Todo'}]},
            {depth: 0, ordered: true, number: 3, runs: [{text: 'Third'}]},
        ]},
        {type: 'table', headers: ['K', 'V'], rows: [['a', '1']]},
    ]);
    assert.ok(out.includes('Title'));
    assert.ok(out.includes('Hello world'));
    assert.ok(out.includes('> Quote\n> line 2'));
    assert.ok(out.includes('x := 1'));
    assert.ok(out.includes('[x] Done\n  [ ] Todo\n3. Third'));
    assert.ok(out.includes('K\tV\na\t1'));
});

test('slideToPlainText and slidesToPlainText include speaker notes and slide dividers', () => {
    const slides = [
        {title: 'Intro', blocks: [{type: 'heading', runs: [{text: 'Intro'}]}], notes: 'Remember demo'},
        {title: 'End', blocks: [{type: 'paragraph', runs: [{text: 'Thanks'}]}], notes: ''},
    ];
    assert.equal(pv.slideToPlainText(slides[0]), 'Intro\n\nRemember demo');
    const all = pv.slidesToPlainText(slides, 'Slide');
    assert.ok(all.includes('--- Slide 1 ---\nIntro\n\nRemember demo'));
    assert.ok(all.includes('--- Slide 2 ---\nThanks'));
});

test('canZoom respects zoom bounds', () => {
    assert.equal(pv.canZoom(0.25, -1), false);
    assert.equal(pv.canZoom(0.25, 1), true);
    assert.equal(pv.canZoom(8, 1), false);
    assert.equal(pv.canZoom(8, -1), true);
});

test('runsToRichText keeps tabs and repeated spaces', () => {
    assert.equal(pv.runsToRichText([{text: 'a\tb  <c>', bold: true}], '#3399ff'),
        '<span style="white-space:pre-wrap"><b>a\tb  &lt;c&gt;</b></span>');
});

test('decodeWidth follows the shown size in steps', () => {
    assert.equal(pv.decodeWidth(640, 1), 768);
    assert.equal(pv.decodeWidth(640, 2), 1280);
    assert.equal(pv.decodeWidth(0, 0), 256);
});

test('anchorTarget finds the heading of a link', () => {
    const outline = [{id: 'install', target: 4}, {id: 'configuración', target: 9}];
    assert.equal(pv.anchorTarget(outline, '#Install'), 4);
    assert.equal(pv.anchorTarget(outline, '#configuraci%C3%B3n'), 9);
    assert.equal(pv.anchorTarget(outline, '#100%'), -1);
    assert.equal(pv.anchorTarget(outline, 'https://example.org'), -1);
});
