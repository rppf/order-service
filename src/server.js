'use strict';

const http = require('node:http');

const serviceName = process.env.SERVICE_NAME || 'sample-service';
const port = Number(process.env.PORT || 8080);

// The shared ALB forwards the full request path, so an environment that is
// reachable at "/<deployment-id>/<service>/*" must strip that prefix. The ALB
// health check hits "/health" directly, which is left untouched.
function normalizeBasePath(value) {
  if (!value) return '';
  const trimmed = String(value).trim().replace(/\/+$/, '');
  if (!trimmed || trimmed === '/') return '';
  return trimmed.startsWith('/') ? trimmed : `/${trimmed}`;
}

function stripBasePath(pathname, basePath) {
  if (!basePath) return pathname;
  if (pathname === basePath) return '/';
  if (pathname.startsWith(`${basePath}/`)) return pathname.slice(basePath.length);
  return pathname;
}

function createServer() {
  const basePath = normalizeBasePath(process.env.BASE_PATH);

  return http.createServer((req, res) => {
    const requestUrl = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);
    const pathname = stripBasePath(requestUrl.pathname, basePath);
    res.setHeader('content-type', 'application/json; charset=utf-8');
    res.setHeader('cache-control', 'no-store');

    if (pathname === '/health') {
      res.writeHead(200);
      res.end(JSON.stringify({ status: 'ok', service: serviceName }));
      return;
    }

    res.writeHead(200);
    res.end(JSON.stringify({
      service: serviceName,
      message: `Hello from ${serviceName}`,
      path: pathname,
      basePath: basePath || null,
      timestamp: new Date().toISOString()
    }));
  });
}

if (require.main === module) {
  const server = createServer();
  server.listen(port, '0.0.0.0', () => {
    console.log(`${serviceName} listening on port ${port}`);
  });
}

module.exports = { createServer, normalizeBasePath, stripBasePath };
