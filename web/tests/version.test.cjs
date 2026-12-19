'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const layout = fs.readFileSync(path.join(__dirname, '../views/public/layout.html'), 'utf8');

function loadConsoleVersion(config, release, indicator, update, notes) {
    const start = layout.indexOf('(function checkConsoleVersion()');
    const end = layout.indexOf('(function initServerUpdateModal()', start);
    assert.ok(start >= 0 && end > start, 'version check block must exist');
    const source = layout.slice(start, end);
    const window = {
        nps: config,
        fetch: async () => ({ ok: true, json: async () => release }),
    };
    const context = vm.createContext({
        nps: config,
        fetch: window.fetch,
        window,
        document: {
            getElementById(id) {
                if (id === 'nps-version-indicator') return indicator;
                if (id === 'nps-version-update') return update;
                if (id === 'server-update-notes') return notes;
                return null;
            },
        },
        npsIsEnglish: () => true,
    });
    vm.runInContext(source, context);
}

const cases = [
    {
        name: 'four-part update is shown',
        current: '1.1.61.9',
        latest: 'v1.1.61.10',
        updateAvailable: true,
        expected: true,
    },
    {
        name: 'older fork revision is not shown',
        current: '1.1.61.10',
        latest: 'v1.1.61.9',
        updateAvailable: true,
        expected: false,
    },
    {
        name: 'new upstream baseline is shown',
        current: '1.1.61.99',
        latest: 'v1.1.62.1',
        updateAvailable: true,
        expected: true,
    },
    {
        name: 'same baseline without fork revision is older',
        current: '1.1.61.2',
        latest: 'v1.1.61',
        updateAvailable: true,
        expected: false,
    },
    {
        name: 'three-part current version sorts before fork release',
        current: '1.1.61',
        latest: 'v1.1.61.1',
        updateAvailable: true,
        expected: true,
    },
    {
        name: 'server no-update decision is honored',
        current: '1.1.61.1',
        latest: 'v1.1.61.2',
        updateAvailable: false,
        expected: false,
    },
];

for (const testCase of cases) {
    test(testCase.name, async () => {
        const classes = new Set();
        const attributes = new Map();
        const indicator = {
            classList: { add: value => classes.add(value) },
            setAttribute: (name, value) => attributes.set(name, value),
        };
        const update = { textContent: '', hidden: true };
        const notes = { href: '' };
        loadConsoleVersion(
            { version: testCase.current, repository: 'Augenste99/nps' },
            {
                latest: testCase.latest,
                update_available: testCase.updateAvailable,
                release_url: 'https://github.com/Augenste99/nps/releases/tag/' + testCase.latest,
            },
            indicator,
            update,
            notes,
        );
        await new Promise(resolve => setImmediate(resolve));
        assert.equal(classes.has('is-update'), testCase.expected);
        assert.equal(update.hidden, !testCase.expected);
        assert.equal(attributes.get('href'), 'https://github.com/Augenste99/nps/releases/tag/' + testCase.latest);
        assert.equal(notes.href, 'https://github.com/Augenste99/nps/releases/tag/' + testCase.latest);
    });
}
