import { expect, test, vi } from 'vitest'
import type { InkKitEditor, TextInputPreferences } from '@withmarfa/inkkit'
import { ItemEditor, fontFamily, type EditorSettings } from '../src/editor'

const standard: EditorSettings = {
  font: null,
  codeFont: null,
  textSize: 15,
  pageWidth: 640,
  checksSpelling: true,
  smartQuotes: false,
  continuesLists: true,
  highlight: { light: '#ffcc0061', dark: '#ffd60a61' },
}

async function withEditor(
  source: string,
  run: (editor: ItemEditor, root: HTMLElement) => void | Promise<void>,
) {
  const root = document.createElement('div')
  document.body.append(root)
  const editor = await ItemEditor.mount(root, {
    changed() {},
    stateChanged() {},
    openLink() {},
    copy() {},
    found() {},
    outline() {},
    headingInView() {},
  })
  editor.setItem('note')
  editor.load(source, 1)
  try {
    await run(editor, root)
  } finally {
    await editor.destroy()
    root.remove()
  }
}

const engineOf = (editor: ItemEditor) => (editor as unknown as { engine: InkKitEditor }).engine

/** Puts the caret at offset `at` of the text and types `text`, as the person does. */
function typeAt(editor: ItemEditor, at: number, text: string) {
  const engine = engineOf(editor)
  const snapshot = engine.textSnapshot(1)
  engine.selectTextRange({ snapshotId: snapshot.snapshotId, from: at, to: at })
  for (const character of text) engine.insertText(character, 1)
}

function caretAtEnd(editor: ItemEditor) {
  const engine = engineOf(editor)
  const snapshot = engine.textSnapshot(1)
  const end = snapshot.text.length
  engine.selectTextRange({ snapshotId: snapshot.snapshotId, from: end, to: end })
}

test('the fonts, size and width reach the engine’s tokens, and change while the item is open', async () =>
  withEditor('Text\n', (editor, root) => {
    editor.setSettings({
      ...standard,
      font: 'Charter',
      codeFont: 'Menlo',
      textSize: 18,
      pageWidth: 800,
    })
    expect(root.style.getPropertyValue('--inkkit-font-family')).toBe('"Charter", sans-serif')
    expect(root.style.getPropertyValue('--inkkit-monospace-font')).toBe('"Menlo", monospace')
    expect(root.style.getPropertyValue('--inkkit-font-size')).toBe('18px')
    expect(root.style.getPropertyValue('--inkkit-reading-width')).toBe('800px')

    editor.setSettings(standard)
    expect(root.style.getPropertyValue('--inkkit-font-family')).toBe('-apple-system, sans-serif')
    expect(root.style.getPropertyValue('--inkkit-monospace-font')).toBe('ui-monospace, monospace')
    expect(root.style.getPropertyValue('--inkkit-font-size')).toBe('15px')
    expect(root.style.getPropertyValue('--inkkit-reading-width')).toBe('640px')
    expect(editor.snapshot().text).toBe('Text\n')
    expect(editor.markdown()).toBeNull()
  }))

test('the highlight colour reaches the root as a light and a dark colour, and changes while the item is open', async () =>
  withEditor('A ==marked== word\n', (editor, root) => {
    editor.setSettings(standard)
    expect(root.style.getPropertyValue('--inkkit-highlight-background')).toBe(
      'light-dark(#ffcc0061, #ffd60a61)',
    )
    editor.setSettings({ ...standard, highlight: { light: '#007aff61', dark: '#0a84ff61' } })
    expect(root.style.getPropertyValue('--inkkit-highlight-background')).toBe(
      'light-dark(#007aff61, #0a84ff61)',
    )
    expect(root.querySelector('mark')?.textContent).toBe('marked')
    expect(editor.snapshot().text).toBe('A ==marked== word\n')
    expect(editor.markdown()).toBeNull()
  }))

test('a highlight colour that is not eight hexadecimal digits leaves the last good one', async () =>
  withEditor('Text\n', (editor, root) => {
    editor.setSettings(standard)
    editor.setSettings({
      ...standard,
      highlight: { light: 'red; } body { color: red', dark: '#ffd60a61' },
    })
    editor.setSettings({ ...standard, highlight: { light: '#ffcc00', dark: '#ffd60a' } })
    expect(root.style.getPropertyValue('--inkkit-highlight-background')).toBe(
      'light-dark(#ffcc0061, #ffd60a61)',
    )
  }))

test('a family name is quoted and escaped, so it is only ever a name', () => {
  expect(fontFamily('Times New Roman', 'text')).toBe('"Times New Roman", sans-serif')
  expect(fontFamily('Odd "Quoted" \\ Name', 'code')).toBe('"Odd \\"Quoted\\" \\\\ Name", monospace')
  expect(fontFamily('Two\nLines; } body { color: red', 'text')).toBe(
    '"Two\\a Lines; } body { color: red", sans-serif',
  )
  expect(fontFamily(null, 'text')).toBe('-apple-system, sans-serif')
  expect(fontFamily(null, 'code')).toBe('ui-monospace, monospace')
})

test('a size or width that is not a positive number leaves the last good one', async () =>
  withEditor('Text\n', (editor, root) => {
    editor.setSettings(standard)
    editor.setSettings({ ...standard, textSize: Number.NaN, pageWidth: -4 })
    expect(root.style.getPropertyValue('--inkkit-font-size')).toBe('15px')
    expect(root.style.getPropertyValue('--inkkit-reading-width')).toBe('640px')
  }))

test('spelling, smart quotes and lists reach the engine’s input preferences', async () =>
  withEditor('Text\n', (editor) => {
    const engine = engineOf(editor)
    const set = vi.spyOn(engine, 'setTextInputPreferences')
    editor.setSettings({
      ...standard,
      checksSpelling: false,
      smartQuotes: true,
      continuesLists: false,
    })
    expect(set).toHaveBeenLastCalledWith({
      spellcheck: false,
      smartPunctuation: true,
      continueLists: false,
    } satisfies TextInputPreferences)
    editor.setSettings(standard)
    expect(set).toHaveBeenLastCalledWith({
      spellcheck: true,
      smartPunctuation: false,
      continueLists: true,
    } satisfies TextInputPreferences)
  }))

test('check spelling turns the browser’s spelling marks on and off', async () =>
  withEditor('Text\n', (editor, root) => {
    const surface = () => root.querySelector('[contenteditable="true"]')
    editor.setSettings({ ...standard, checksSpelling: false })
    expect(surface()?.getAttribute('spellcheck')).toBe('false')
    editor.setSettings({ ...standard, checksSpelling: true })
    expect(surface()?.getAttribute('spellcheck')).toBe('true')
  }))

test('smart quotes and dashes change what is typed, and only while they are on', async () =>
  withEditor('Start\n', (editor) => {
    editor.setSettings({ ...standard, smartQuotes: true })
    caretAtEnd(editor)
    const end = engineOf(editor).textSnapshot(1).text.length
    typeAt(editor, end, ' "hi" it\'s a -- b')
    expect(editor.snapshot().text).toBe('Start “hi” it’s a – b\n')

    editor.setSettings({ ...standard, smartQuotes: false })
    const after = engineOf(editor).textSnapshot(1).text.length
    typeAt(editor, after, ' "x" --')
    expect(editor.snapshot().text).toBe('Start “hi” it’s a – b "x" --\n')
  }))

test('smart quotes leave code, a link’s address, a web address and a wiki link as typed', async () =>
  withEditor('Start\n', (editor) => {
    editor.setSettings({ ...standard, smartQuotes: true })
    const typed = [
      ' `a "b" --',
      ' [x](https://e.com/"q"--',
      " https://e.com/it's--",
      ' [[Bob\'s "page"--',
    ].join('')
    caretAtEnd(editor)
    const end = engineOf(editor).textSnapshot(1).text.length
    typeAt(editor, end, typed)
    // Formatted mode escapes the literal brackets and backtick it saves; the quotes and hyphens stay as typed.
    const saved = editor.snapshot().text
    expect(saved.replace(/\\([`[(])/g, '$1')).toBe(`Start${typed}\n`)
    expect(saved).not.toMatch(/[\u2018\u2019\u201c\u201d\u2013\u2014]/)
  }))

test('smart quotes leave a code block as typed', async () => {
  const source = '```\ncode\n```\n'
  await withEditor(source, (editor) => {
    editor.setSettings({ ...standard, smartQuotes: true })
    const text = engineOf(editor).textSnapshot(1).text
    typeAt(editor, text.indexOf('code') + 4, ' "x" -- \'y\'')
    expect(editor.snapshot().text).toBe('```\ncode "x" -- \'y\'\n```\n')
  })
})

test('undo after a smart quote takes the typing back to the text as it was', async () =>
  withEditor('Start\n', (editor) => {
    editor.setSettings({ ...standard, smartQuotes: true })
    caretAtEnd(editor)
    const end = engineOf(editor).textSnapshot(1).text.length
    typeAt(editor, end, ' "a"')
    expect(editor.snapshot().text).toBe('Start “a”\n')
    while (editor.snapshot().text !== 'Start\n' && engineOf(editor).commandState().commands.undo)
      editor.undo()
    expect(editor.snapshot().text).toBe('Start\n')
  }))

test('smart quotes never rewrite text an item already holds, or text that is loaded into the page', async () => {
  const source = 'She said "hello" -- and it\'s "fine".\n\n- one\n- two\n'
  await withEditor(source, (editor) => {
    editor.setSettings({ ...standard, smartQuotes: true, continuesLists: true })
    expect(editor.snapshot().text).toBe(source)
    expect(editor.markdown()).toBeNull()

    editor.reload(source, 2)
    expect(editor.snapshot(2).text).toBe(source)
    expect(editor.markdown()).toBeNull()

    editor.load('Another "item" -- here\n', 3)
    expect(editor.snapshot(3).text).toBe('Another "item" -- here\n')
    expect(editor.markdown()).toBeNull()
  })
})

test('smart quotes never rewrite pasted text', async () =>
  withEditor('Start\n', async (editor) => {
    editor.setSettings({ ...standard, smartQuotes: true })
    caretAtEnd(editor)
    await engineOf(editor).paste({ text: ' "pasted" -- it\'s' }, 1)
    expect(editor.snapshot().text).toBe('Start "pasted" -- it\'s\n')
    await engineOf(editor).paste({ text: ' "md"', markdown: ' "md" -- \'x\'' }, 1)
    expect(editor.snapshot().text).toBe('Start "pasted" -- it\'s "md" -- \'x\'\n')
  }))

test('Return in a list starts the next entry only while continue lists is on', async () =>
  withEditor('- one\n', (editor) => {
    const engine = engineOf(editor)
    editor.setSettings({ ...standard, continuesLists: true })
    caretAtEnd(editor)
    expect(engine.keyDown({ key: 'Enter' }, 1)).toBe(true)
    for (const character of 'two') engine.insertText(character, 1)
    expect(editor.snapshot().text).toBe('- one\n- two\n')

    // With it off, Return starts a new paragraph in the same entry.
    editor.setSettings({ ...standard, continuesLists: false })
    caretAtEnd(editor)
    engine.keyDown({ key: 'Enter' }, 1)
    for (const character of 'more') engine.insertText(character, 1)
    expect(editor.snapshot().text).toBe('- one\n- two\n\n  more\n')
  }))

test('turning list continuation off never changes a list the item holds', async () => {
  const source = '- one\n- two\n\n1. first\n2. second\n'
  await withEditor(source, (editor) => {
    editor.setSettings({ ...standard, continuesLists: false })
    expect(editor.snapshot().text).toBe(source)
    expect(editor.markdown()).toBeNull()
  })
})

test('settings given before the first item loads hold for it', async () => {
  const root = document.createElement('div')
  document.body.append(root)
  const editor = await ItemEditor.mount(root, {
    changed() {},
    stateChanged() {},
    openLink() {},
    copy() {},
    found() {},
    outline() {},
    headingInView() {},
  })
  try {
    editor.setSettings({ ...standard, smartQuotes: true, textSize: 20 })
    editor.setItem('note')
    editor.load('Start\n', 1)
    expect(root.style.getPropertyValue('--inkkit-font-size')).toBe('20px')
    caretAtEnd(editor)
    for (const character of ' "a"') engineOf(editor).insertText(character, 1)
    expect(editor.snapshot().text).toBe('Start “a”\n')
  } finally {
    await editor.destroy()
    root.remove()
  }
})
