import { readFileSync, writeFileSync } from 'node:fs';

const releases = JSON.parse(readFileSync(0, 'utf8')).flat();
const repo = 'https://github.com/BanananaKK/YadaFlow';
let source = readFileSync('README.md', 'utf8');
const rows = [
  '| 平台 | 最新版本与更新说明 | GitHub 下载 | 系统要求 |',
  '| --- | --- | --- | --- |',
];

for (const [platform, extension, requirement] of [
  ['iOS', 'ipa', 'iOS 16.0+ · arm64'],
  ['Android', 'apk', 'Android 8.0+'],
]) {
  const prefix = 'YadaFlow_' + platform + '_';
  const candidates = releases.filter(r =>
    !r.draft && !r.prerelease && r.tag_name.startsWith(prefix) &&
    /^\d+(?:\.\d+)+$/.test(r.tag_name.slice(prefix.length))
  );
  candidates.sort((a, b) => b.tag_name.localeCompare(a.tag_name, 'en', { numeric: true }));
  const result = candidates.find(r => r.assets.some(a => a.name.toLowerCase().endsWith('.' + extension)));
  if (!result) throw Error('Missing stable release for ' + platform);
  const version = result.tag_name.slice(prefix.length);
  const assets = result.assets.filter(a => a.name.toLowerCase().endsWith('.' + extension));
  const asset = assets.find(a => a.name === 'YadaFlow-' + platform + '-' + version + '.' + extension)
    ?? (assets.length === 1 ? assets[0] : null);
  const page = repo + '/releases/tag/' + result.tag_name;
  const badgePrefix = '<a href="' + repo + '/releases/tag/' + prefix;
  source = source.split('\n').map(line => {
    if (!line.includes(badgePrefix) || !line.includes('<img alt="' + platform + ' ')) return line;
    return line.replace(/href="[^"]+"/, 'href="' + page + '"');
  }).join('\n');
  const download = asset ? repo + '/releases/download/' + result.tag_name + '/' +
    encodeURIComponent(asset.name).replaceAll('(', '%28').replaceAll(')', '%29') : page;
  rows.push(`| ${platform} | [${version}](${page}) | [下载 ${extension.toUpperCase()}](${download}) | ${requirement} |`);
}

const original = readFileSync('README.md', 'utf8');
const start = '<!-- downloads:start -->';
const end = '<!-- downloads:end -->';
if (source.split(start).length !== 2 || source.split(end).length !== 2 ||
    source.indexOf(start) >= source.indexOf(end)) throw Error('Check README download markers');
const updated = source.slice(0, source.indexOf(start)) +
  [start, '', ...rows, '', end].join('\n') + source.slice(source.indexOf(end) + end.length);
if (updated !== original) writeFileSync('README.md', updated);
