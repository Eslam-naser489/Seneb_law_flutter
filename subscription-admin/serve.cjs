const { createServer } = require('node:http');
const { readFile } = require('node:fs/promises');
const { join } = require('node:path');
const files = new Map([
  ['/', ['index.html', 'text/html']],
  ['/admin.js', ['admin.js', 'text/javascript']],
  ['/config.js', ['config.js', 'text/javascript']],
]);
createServer(async (req, res) => {
  const file = files.get(req.url);
  if (!file || req.method !== 'GET') {
    res.writeHead(404).end();
    return;
  }
  try {
    const data = await readFile(join(__dirname, file[0]));
    res.writeHead(200, {'Content-Type': file[1] + '; charset=utf-8', 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', 'X-Frame-Options': 'DENY', 'Referrer-Policy': 'no-referrer'});
    res.end(data);
  } catch {
    res.writeHead(500).end();
  }
}).listen(8080, '127.0.0.1', () => console.log('http://127.0.0.1:8080'));
