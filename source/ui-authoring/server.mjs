import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.dirname(fileURLToPath(import.meta.url));
const snapshot = JSON.parse(fs.readFileSync(path.join(root, 'artifacts/snapshot.json'), 'utf8').replace(/^\uFEFF/, ''));
const baseline = path.join(snapshot.Backup, 'Original-UI');
const types = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css', '.png': 'image/png', '.webp': 'image/webp', '.glb': 'model/gltf-binary', '.ttf': 'font/ttf', '.woff2': 'font/woff2', '.json': 'application/json', '.svg': 'image/svg+xml' };
function insideRoot(directory, filename) {
  const relative = path.relative(directory, filename);
  return relative !== '..' && !relative.startsWith('..' + path.sep) && !path.isAbsolute(relative);
}
const server = http.createServer((request, response) => {
  if (!['GET', 'HEAD'].includes(request.method)) { response.writeHead(405); response.end(); return; }
  try {
    const url = new URL(request.url, 'http://127.0.0.1');
    if (url.pathname === '/favicon.ico') { response.writeHead(204); response.end(); return; }
    if (url.pathname === '/revision') {
      const revision = ['index.html', 'visual-upgrades.js', 'visual-preview.js', 'visual-preview.css', 'visual-lightning.js', 'visual-polish.css', 'assets/tac9-globe.glb'].map(file => fs.statSync(path.join(root, file)).mtimeMs).join(',');
      response.writeHead(200, { 'Content-Type': 'text/plain', 'Cache-Control': 'no-store' });
      response.end(revision); return;
    }
    const relative = decodeURIComponent(url.pathname).replace(/^\/+/, '') || 'index.html';
    let filename = path.resolve(root, relative);
    if (!insideRoot(root, filename) || !types[path.extname(filename)]) {
      response.writeHead(403); response.end('Not available'); return;
    }
    if (relative === 'baseline.html') filename = path.join(baseline, 'index.html');
    // Only the existing public-facing UI assets are exposed, read-only. No project source or executables.
    if (!fs.existsSync(filename) && relative.startsWith('assets/')) {
      const candidate = path.resolve(baseline, relative);
      if (!insideRoot(path.join(baseline, 'assets'), candidate)) { response.writeHead(403); response.end(); return; }
      filename = candidate;
    }
    const stat = fs.statSync(filename);
    if (!stat.isFile()) throw new Error('Not a file');
    response.writeHead(200, { 'Content-Type': types[path.extname(filename)], 'Content-Length': stat.size, 'Cache-Control': 'no-store', 'X-Content-Type-Options': 'nosniff', 'Content-Security-Policy': "connect-src 'self' blob:; object-src 'none'; form-action 'none'" });
    if (request.method === 'HEAD') response.end();
    else fs.createReadStream(filename).pipe(response);
  } catch { response.writeHead(404); response.end('Not found'); }
});
server.listen(Number(process.argv[2] || 8893), '127.0.0.1', () => console.log(`TaC9 isolated design preview: http://127.0.0.1:${server.address().port}`));
