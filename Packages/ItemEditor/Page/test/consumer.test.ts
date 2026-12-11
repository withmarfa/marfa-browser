import { readdirSync, readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { expect, test, vi } from 'vitest'
import { InkKitError, type InkKitEditor } from '@withmarfa/inkkit'
import { askLinks, suggestItems, type TextReport } from '../src/bridge'
import {
  ItemEditor,
  guardedCommand,
  hostMessage,
  linkRef,
  outlinePause,
  wikiSuggest,
  type FoundText,
  type OutlineHeading,
} from '../src/editor'

/** Each text the page reported, whole, with its showing. */
type Changes = [string, number][]

async function withEditor(
  source: string,
  run: (
    editor: ItemEditor,
    changes: Changes,
    outlines: OutlineHeading[][],
    found: FoundText[],
  ) => void | Promise<void>,
) {
  const root = document.createElement('div')
  document.body.append(root)
  const changes: Changes = []
  const found: FoundText[] = []
  const outlines: OutlineHeading[][] = []
  // The text of each showing as the app holds it, which each report changes as the app's does.
  const held = new Map<number, string>()
  const report = (report: TextReport) => {
    let text: string
    if (report.type === 'changed') text = report.markdown
    else {
      const before = held.get(report.generation) ?? ''
      text =
        before.slice(0, report.start) +
        report.inserted +
        before.slice(report.start + report.removed)
      expect(text.length).toBe(report.length)
    }
    held.set(report.generation, text)
    changes.push([text, report.generation])
  }
  const editor = await ItemEditor.mount(root, {
    changed: report,
    stateChanged() {},
    openLink() {},
    copy() {},
    found: (state) => found.push(state),
    outline: (headings) => outlines.push(headings),
    headingInView() {},
  })
  for (const name of ['load', 'reload'] as const) {
    const replace = editor[name].bind(editor)
    editor[name] = (text, generation, editable) => {
      held.set(generation, text)
      replace(text, generation, editable)
    }
  }
  editor.setItem('note')
  editor.load(source, 1)
  try {
    await run(editor, changes, outlines, found)
  } finally {
    await editor.destroy()
    root.remove()
  }
}

const engineOf = (editor: ItemEditor) => (editor as unknown as { engine: InkKitEditor }).engine

/** Types `text` at the end of the page's text, as the person does. */
function typeAtEnd(editor: ItemEditor, text: string) {
  const engine = engineOf(editor)
  const snapshot = engine.textSnapshot(1)
  const end = snapshot.text.length
  engine.selectTextRange({ snapshotId: snapshot.snapshotId, from: end, to: end })
  for (const character of text) engine.insertText(character, 1)
}

const corpus = resolve(import.meta.dirname, '../fixtures/corpus')
for (const name of readdirSync(corpus).filter((name) => name.endsWith('.md'))) {
  const source = readFileSync(resolve(corpus, name), 'utf8')
  test(name + ' is held byte for byte, kept through an edit, and restored by undo', async () =>
    withEditor(source, (editor, changes) => {
      expect(editor.snapshot().text).toBe(source)
      expect(editor.markdown()).toBeNull()
      expect(changes).toEqual([])
      const engine = engineOf(editor)
      const text = engine.textSnapshot(1)
      const at = text.text.indexOf('EDIT HERE') + 'EDIT HERE'.length
      expect(at).toBeGreaterThan(8)
      engine.selectTextRange({ snapshotId: text.snapshotId, from: at, to: at })
      engine.insertText('!', 1)
      // An edit keeps every block it did not reach.
      expect(editor.snapshot().text).toBe(source.replace('EDIT HERE', 'EDIT HERE!'))
      editor.undo()
      expect(editor.snapshot().text).toBe(source)
    }),
  )
}

test('an embed or a picture stays the Markdown the item holds, since the page draws none', async () => {
  const source = 'Look ![[photo.png|400]] and ![alt](https://example.com/a.png) and ![](b.png)\n'
  await withEditor(source, (editor) => {
    expect(editor.markdown()).toBeNull()
    typeAtEnd(editor, '!')
    expect(editor.snapshot().text).toBe(source.replace(/\n$/, '!\n'))
  })
})

test('an edit through a formatting command keeps what it did not reach', async () =>
  withEditor('Keep &amp; these words here\n', (editor) => {
    const engine = engineOf(editor)
    const text = engine.textSnapshot(1)
    const from = text.text.indexOf('words')
    engine.selectTextRange({ snapshotId: text.snapshotId, from, to: from + 'words'.length })
    editor.format('bold')
    expect(editor.snapshot().text).toBe('Keep &amp; these **words** here\n')
  }))

test('a flush of a generation the page has reloaded past hands back nothing, since the reload reported it', async () =>
  withEditor('Milk\n', (editor, changes) => {
    editor.format('taskList')
    editor.reload('Outside\n', 2)
    expect(changes).toEqual([['- [ ] Milk\n', 1]])
    expect(editor.flush(1)).toBeNull()
  }))

test('explicit flush returns a pending edit without a later duplicate report', async () =>
  withEditor('Milk\n', async (editor, changes) => {
    editor.format('taskList')
    expect(editor.flush(1)).toEqual({ markdown: '- [ ] Milk\n', generation: 1, sequence: 1 })
    await Promise.resolve()
    expect(changes).toEqual([])
    expect(editor.flush(1)).toBeNull()
  }))

test('a flush hands over the number of the showing its text was typed into', async () =>
  withEditor('Milk\n', (editor) => {
    editor.reload('Bread\n', 4)
    editor.format('taskList')
    expect(editor.flush(4)).toEqual({ markdown: '- [ ] Bread\n', generation: 4, sequence: 1 })
  }))

test('text typed and not yet reported goes to the app before a load replaces it', async () =>
  withEditor('One\n', (editor, changes) => {
    typeAtEnd(editor, 'two')
    editor.load('Other item\n', 2)
    expect(changes.at(-1)).toEqual(['Onetwo\n', 1])
    expect(editor.snapshot().text).toBe('Other item\n')
    expect(editor.markdown()).toBeNull()
  }))

test('a reload with the app’s newer text never reaches typing the page has not reported', async () =>
  withEditor('One\n', (editor, changes) => {
    typeAtEnd(editor, 'two')
    editor.reload('One changed elsewhere\n', 2)
    expect(changes.map(([text]) => text)).toContain('Onetwo\n')
  }))

test('find selects and counts matches, follows a change from elsewhere, and never changes the text', async () => {
  const source = 'Tram one &amp; *tram* two\r\n\r\nNo TRAM here\r\n'
  await withEditor(source, (editor, changes, _outlines, found) => {
    editor.find('tram', null)
    expect(found.at(-1)).toEqual({ query: 'tram', current: 1, total: 3, totalIsAtLeast: false })
    editor.find('tram', 'previous')
    expect(found.at(-1)).toEqual({ query: 'tram', current: 3, total: 3, totalIsAtLeast: false })
    editor.find('tram', 'next')
    expect(found.at(-1)).toEqual({ query: 'tram', current: 1, total: 3, totalIsAtLeast: false })
    editor.find('azulejo', null)
    expect(found.at(-1)).toEqual({ query: 'azulejo', current: 0, total: 0, totalIsAtLeast: false })
    editor.find('tram', null)
    editor.reload('A tram\n', 2)
    expect(found.at(-1)).toMatchObject({ query: 'tram', total: 1 })
    editor.closeFind()
    expect(editor.markdown()).toBeNull()
    expect(editor.snapshot().text).toBe('A tram\n')
    expect(changes).toEqual([])
  })
})

test('an input refused for folded text is told to the app with what the person typed', () => {
  const error = new InkKitError('hidden-text', 'The edit was not applied.')
  expect(hostMessage(error)).toEqual({ type: 'hiddenText', text: '' })
  Object.defineProperty(error, 'refused', { value: { text: 'abc', markdown: '**abc**' } })
  expect(hostMessage(error)).toEqual({ type: 'hiddenText', text: '**abc**' })
  Object.defineProperty(error, 'refused', { value: { text: 'abc' } })
  expect(hostMessage(error)).toEqual({ type: 'hiddenText', text: 'abc' })
  expect(hostMessage(new InkKitError('file-unavailable', 'Preview unavailable'))).toEqual({
    type: 'diagnostic',
    message: 'Preview unavailable',
  })
  expect(hostMessage(new InkKitError('preservation', 'Refused'))).toEqual({
    type: 'error',
    message: 'Refused',
  })
})

test('a refused edit stays out of the item and reaches the app', async () => {
  const posted: unknown[] = []
  window.webkit = { messageHandlers: { host: { postMessage: (message) => posted.push(message) } } }
  try {
    await withEditor('A <!--note--> B\n', (editor) => {
      // A code block cannot hold the hidden comment, so InkKit refuses the conversion.
      expect(guardedCommand(() => editor.format('codeBlock'))).toMatchObject({
        commandError: 'preservation',
      })
      expect(editor.snapshot().text).toBe('A <!--note--> B\n')
      expect(posted).toMatchObject([{ type: 'error' }])
    })
  } finally {
    delete window.webkit
  }
})

test('load takes the focus off the text, and a read-only item refuses a command', async () =>
  withEditor('One\r\nTwo\r\n', (editor) => {
    editor.focus()
    expect(document.activeElement?.matches('.ProseMirror')).toBe(true)
    editor.load('Three\r\n\r\nFour\r\n', 2)
    expect(document.activeElement?.matches('.ProseMirror')).toBe(false)
    editor.focus()
    expect(editor.markdown()).toBeNull()
    editor.format('heading', 1)
    // The item's own line endings are kept.
    expect(editor.snapshot().text).toBe('Three\r\n\r\n# Four\r\n')
    editor.undo()
    expect(editor.snapshot().text).toBe('Three\r\n\r\nFour\r\n')
    editor.reload('Five\r\n', 3, false)
    expect(guardedCommand(() => editor.format('bold'))).toMatchObject({
      commandError: 'read-only',
    })
    expect(editor.snapshot().text).toBe('Five\r\n')
  }))

test("the page asks the app's items and falls back to nothing when it cannot", async () => {
  const requests: unknown[] = []
  const answer = { current: undefined as unknown }
  Object.defineProperty(window, 'webkit', {
    configurable: true,
    value: {
      messageHandlers: {
        items: {
          postMessage: async (request: unknown) => {
            requests.push(request)
            return answer.current
          },
        },
      },
    },
  })
  try {
    answer.current = ['Garden ideas', 7, 'Bike service']
    expect(await suggestItems('g', 'note')).toEqual(['Garden ideas', 'Bike service'])
    answer.current = null
    expect(await suggestItems('g', 'note')).toEqual([])
    const links = [{ raw: '[[A]]', target: 'A' }]
    answer.current = { links: [{ missing: true }] }
    expect(await askLinks('note', links)).toEqual([true])
    answer.current = { links: [{ missing: 'yes' }] }
    expect(await askLinks('note', links)).toBeNull()
    answer.current = { links: [] }
    expect(await askLinks('note', links)).toBeNull()
    expect(requests).toHaveLength(5)
    const controller = new AbortController()
    answer.current = ['Typed past']
    controller.abort()
    expect(await wikiSuggest('g', { documentId: 'note', signal: controller.signal })).toEqual([])
    delete (window as { webkit?: unknown }).webkit
    expect(await suggestItems('g', 'note')).toEqual([])
    expect(await askLinks('note', links)).toBeNull()
  } finally {
    delete (window as { webkit?: unknown }).webkit
  }
})

test('a link by identity shows its title, where a backslash is text and nothing is escaped', async () => {
  const identity = '22222222-2222-4222-8222-222222222222'
  const labels = ['back\\slash', 'A#B', 'Café 日本語']
  const source = labels.map((label) => `See [[${identity}|${label}]]\n`).join('\n')
  await withEditor(source, (editor) => {
    expect(editor.markdown()).toBeNull()
    expect(editor.snapshot().text).toBe(source)
    const shown = document.querySelector('.ProseMirror')!.textContent!
    for (const label of labels) expect(shown).toContain('See ' + label)
    expect(shown).not.toContain(identity)
  })
})

test('a link typed in double brackets becomes a link and is saved as typed', async () => {
  const identity = '22222222-2222-4222-8222-222222222222'
  const links = ['[[Garden ideas]]', `[[${identity}|Garden ideas]]`, '[[Garden ideas#Soil|soil]]']
  for (const link of links)
    await withEditor('See\n', (editor) => {
      typeAtEnd(editor, link)
      expect(document.querySelectorAll('.inkkit-wiki-link')).toHaveLength(1)
      expect(editor.snapshot().text).toBe(`See${link}\n`)
    })
})

test('a link in a table cell names the page before the escaped pipe, and keeps its spelling', async () => {
  const source = '| Plan | Note |\n| --- | --- |\n| [[Plan\\|Label]] | x |\n'
  const seen: unknown[] = []
  Object.defineProperty(window, 'webkit', {
    configurable: true,
    value: {
      messageHandlers: {
        items: {
          postMessage: async (request: { type: string; links?: unknown }) => {
            if (request.type === 'resolve') seen.push(request.links)
            return { links: [{ missing: false }] }
          },
        },
      },
    },
  })
  try {
    await withEditor(source, async (editor) => {
      expect(editor.snapshot().text).toBe(source)
      expect(editor.markdown()).toBeNull()
      await Promise.resolve()
      await Promise.resolve()
    })
    expect(seen).toEqual([[{ raw: '[[Plan\\|Label]]', target: 'Plan', alias: 'Label' }]])
  } finally {
    delete (window as { webkit?: unknown }).webkit
  }
})

test('a link as the app tells links apart carries its heading and its alias', () => {
  expect(linkRef({ raw: '[[A#B|c]]', target: 'A', fragment: 'B', label: 'c' } as never)).toEqual({
    raw: '[[A#B|c]]',
    target: 'A',
    heading: 'B',
    alias: 'c',
  })
  expect(linkRef({ raw: '[[A]]', target: 'A', label: 'A' } as never)).toEqual({
    raw: '[[A]]',
    target: 'A',
  })
})

test('a wiki link is drawn for every form Marfa reads as one link', async () => {
  const drawn = ['a]b', 'a[b', '[c', '[', 'c[', 'a|b|c', 'a#b#c', 'a#', 'a|', 'x [y] z', 'id|a|b']
  for (const inner of drawn)
    await withEditor(`See [[${inner}]] end\n`, (editor) => {
      expect(document.querySelectorAll('.inkkit-wiki-link'), inner).toHaveLength(1)
      expect(editor.snapshot().text).toBe(`See [[${inner}]] end\n`)
    })
})

test('a link whose brackets touch more opening brackets stays exact source', async () => {
  for (const inner of ['[[c', '[[[c', 'c[[', '[[]'])
    await withEditor(`[[${inner}]]\n`, (editor) => {
      expect(document.querySelectorAll('.inkkit-wiki-link'), inner).toHaveLength(0)
      expect(editor.snapshot().text).toBe(`[[${inner}]]\n`)
    })
})

test('the outline goes to the heading at its place, or to the first with its text once the text has moved', async () => {
  await withEditor(
    '# Plan\n\ntext\n\n## Days\n\none\n\n## **Days**\n\ntwo\n\n### Trams\n',
    (editor) => {
      const engine = engineOf(editor)
      const shown = engine.textSnapshot(1).text
      const caret = () => engine.textSnapshot(1).selection.from
      // Two headings read "Days": the place chooses between them.
      expect(editor.goToHeading(2, 'Days')).toBe(true)
      expect(caret()).toBe(shown.lastIndexOf('Days'))
      // A place that reads other text, as after a heading was added above, goes to the first with the text.
      expect(editor.goToHeading(2, 'trams')).toBe(true)
      expect(caret()).toBe(shown.indexOf('Trams'))
      expect(editor.goToHeading(0, 'Gone')).toBe(false)
      expect(caret()).toBe(shown.indexOf('Trams'))
    },
  )
})

test('the page tells the app its outline as it loads, then only after a pause in changes that changed it', async () => {
  await withEditor(
    '> ## Quoted\n\nSetext\n======\n\n- ## In a list\n\n# ==Key== `points`\n\n#\n\ntail\n',
    (editor, _changes, outlines) => {
      expect(outlines).toEqual([
        [
          { level: 2, text: 'Quoted' },
          { level: 1, text: 'Setext' },
          { level: 2, text: 'In a list' },
          { level: 1, text: 'Key points' },
          { level: 1, text: '' },
        ],
      ])
      vi.useFakeTimers()
      try {
        // Typing that leaves the headings as they were tells the app nothing.
        typeAtEnd(editor, 'more')
        vi.advanceTimersByTime(outlinePause)
        expect(outlines).toHaveLength(1)
        editor.format('heading', 2)
        typeAtEnd(editor, ' words')
        vi.advanceTimersByTime(outlinePause - 1)
        expect(outlines).toHaveLength(1)
        vi.advanceTimersByTime(1)
        expect(outlines).toHaveLength(2)
        expect(outlines[1]?.at(-1)).toEqual({ level: 2, text: 'tailmore words' })
      } finally {
        vi.useRealTimers()
      }
    },
  )
})
