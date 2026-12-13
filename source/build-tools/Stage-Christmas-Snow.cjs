const fs = require('node:fs');
const path = require('node:path');

module.exports = function stageChristmasSnow(project, splashDirectory) {
  const source = path.join(project, 'src', 'snow');
  const destination = path.join(splashDirectory, 'snow');
  fs.mkdirSync(destination, {recursive: true});
  for (const name of ['snow.js', 'snow.css', 'ice-crystals.webp']) {
    fs.copyFileSync(path.join(source, name), path.join(destination, name));
  }
};

