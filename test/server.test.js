'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
  createServer,
  normalizeBasePath,
  stripBasePath
} = require('../src/server');

async function withServer(handler, env = {}) {
  const previous = {};
  for (const [key, value] of Object.entries(env)) {
    previous[key] = process.env[key];
    process.env[key] = value;
  }

  const server = createServer();
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const address = server.address();
  try {
    await handler(`http://127.0.0.1:${address.port}`);
  } finally {
    await new Promise((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
    for (const [key, value] of Object.entries(previous)) {
      if (value === undefined) {
        delete process.env[key];
      } else {
        process.env[key] = value;
      }
    }
  }
}

test('GET /health returns healthy JSON', async () => {
  await withServer(async (baseUrl) => {
    const response = await fetch(`${baseUrl}/health`);
    assert.equal(response.status, 200);
    const body = await response.json();
    assert.equal(body.status, 'ok');
  });
});

test('GET / returns the service payload', async () => {
  await withServer(async (baseUrl) => {
    const response = await fetch(`${baseUrl}/`);
    assert.equal(response.status, 200);
    const body = await response.json();
    assert.equal(typeof body.service, 'string');
    assert.equal(body.message.startsWith('Hello from '), true);
  });
});

test('strips the preview base path before routing', async () => {
  const basePath = '/b-login-fix-7a3b41/order-service';

  await withServer(async (url) => {
    const health = await fetch(`${url}${basePath}/health`);
    assert.equal(health.status, 200);
    assert.equal((await health.json()).status, 'ok');

    const root = await fetch(`${url}${basePath}/`);
    const body = await root.json();
    assert.equal(body.message.startsWith('Hello from '), true);
    assert.equal(body.path, '/');
    assert.equal(body.basePath, basePath);

    const nested = await fetch(`${url}${basePath}/orders/42`);
    assert.equal((await nested.json()).path, '/orders/42');
  }, { BASE_PATH: basePath });
});

test('leaves unprefixed requests untouched', async () => {
  await withServer(async (url) => {
    const response = await fetch(`${url}/health`);
    assert.equal(response.status, 200);
    assert.equal((await response.json()).status, 'ok');
  }, { BASE_PATH: '/developer/order-service/' });
});

test('normalizes and strips base paths', () => {
  assert.equal(normalizeBasePath(undefined), '');
  assert.equal(normalizeBasePath('/'), '');
  assert.equal(normalizeBasePath('developer/order-service/'), '/developer/order-service');
  assert.equal(stripBasePath('/a/b', '/a/b'), '/');
  assert.equal(stripBasePath('/a/b/', '/a/b'), '/');
  assert.equal(stripBasePath('/a/b/c', '/a/b'), '/c');
  assert.equal(stripBasePath('/a/bc', '/a/b'), '/a/bc');
});
