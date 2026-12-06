import { copyFile, mkdir, readFile } from 'node:fs/promises'

const destination = '../Sources/ItemEditor/Editor'
const packageRoot = new URL('../', import.meta.resolve('@withmarfa/inkkit'))
const hostNotices = await readFile('dist/EDITOR-THIRD-PARTY-NOTICES.md', 'utf8')
if (!hostNotices.includes('@withmarfa/inkkit'))
  throw new Error('The editor build did not retain its dependency notices')

await mkdir(destination, { recursive: true })
await copyFile('dist/editor.html', `${destination}/index.html`)
await copyFile('dist/EDITOR-THIRD-PARTY-NOTICES.md', `${destination}/EDITOR-THIRD-PARTY-NOTICES.md`)
for (const [source, file] of [
  ['LICENSE', 'INKKIT-LICENSE.txt'],
  ['NOTICE', 'INKKIT-NOTICE.txt'],
  ['dist/THIRD-PARTY-NOTICES.txt', 'INKKIT-THIRD-PARTY-NOTICES.txt'],
])
  await copyFile(new URL(source, packageRoot), `${destination}/${file}`)
