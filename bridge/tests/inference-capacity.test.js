'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { createInference } = require('../inference');

const BASE_INPUT = Object.freeze({
	instance: 'placeholder',
	url: 'https://provider.example.test/v1/chat/completions',
	headers: { Authorization: 'Bearer test-key' },
	body: '{"model":"fixture-model","messages":[]}',
});

function expectThrowCode(fn, expected) {
	let error = null;
	try { fn(); } catch (err) { error = err; }
	assert.ok(error, 'expected synchronous rejection');
	for (const [key, value] of Object.entries(expected)) assert.equal(error[key], value, 'mismatched ' + key);
}

test('active inference capacity 503 exposes machine-readable inference_capacity code', () => {
	const byActive = createInference({ maxActive: 0 });
	try {
		expectThrowCode(() => byActive.start({ ...BASE_INPUT, instance: byActive.instance, id: 'capacity-job-1' }),
			{ status: 503, code: 'inference_capacity', message: 'Inference capacity reached' });
	} finally { byActive.close(); }

	const byJobs = createInference({ maxJobs: 0 });
	try {
		expectThrowCode(() => byJobs.start({ ...BASE_INPUT, instance: byJobs.instance, id: 'capacity-job-2' }),
			{ status: 503, code: 'inference_capacity', message: 'Inference capacity reached' });
	} finally { byJobs.close(); }
});

test('oversized inference body is rejected with 413 before job creation and can still be used', () => {
	const inference = createInference({ maxBytes: 128 });
	try {
		const big = JSON.stringify({ model: 'fixture-model', messages: [{ role: 'user', content: 'x'.repeat(200) }] });
		expectThrowCode(() => inference.start({ ...BASE_INPUT, instance: inference.instance, id: 'oversize-job-1', body: big }),
			{ status: 413, message: 'Invalid inference body' });
		expectThrowCode(() => inference.start({ ...BASE_INPUT, instance: inference.instance, id: 'type-job-1', body: { model: 'x' } }),
			{ message: 'Invalid inference body' });
		assert.equal(inference.get('oversize-job-1'), null, 'rejected oversized body created no job');
	} finally { inference.close(); }
});
