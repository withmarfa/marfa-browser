import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { expect, test } from 'vitest'
import type { EditorMessage, ItemRequest } from '../src/bridge'
import type { ItemEditor } from '../src/editor'
import type { ItemHeading } from '../src/heading'
import { pageApi } from '../src/page-api'

/** `bridge-messages.json` is the one list of what the page and the app say to each other. The Swift side reads it in
 *  `EditorBridgeTests.swift`. Here the page's own types and its `window.editor` must match it, so a change on one side
 *  only fails a test on one side. */
const list = JSON.parse(
  readFileSync(resolve(import.meta.dirname, '../bridge-messages.json'), 'utf8'),
) as {
  host: Record<string, Record<string, unknown>>
  items: Record<string, Record<string, unknown>>
  pageFunctions: Record<string, { arguments: string[]; testOnly?: boolean; answer?: unknown }>
}

type Body<M extends { type: string }, K extends string> = M extends { type: infer T }
  ? K extends T
    ? Omit<M, 'type'>
    : never
  : never
/** One sample body for each message type, typed by the page's own types: TypeScript refuses a type the page has and
 *  this lacks, one it lacks, a field of the wrong type and a required field left out. The list's values must equal
 *  these, so the list gives each field the type the page sends. */
type Samples<M extends { type: string }> = { [K in M['type']]: Body<M, K> }

const host: Samples<EditorMessage> = {
  ready: {},
  error: { message: 'x' },
  diagnostic: { message: 'x' },
  hiddenText: { text: 'x' },
  changed: { markdown: 'x', generation: 1, sequence: 1 },
  spliced: { generation: 1, sequence: 1, length: 1, start: 0, removed: 0, inserted: 'x' },
  state: {
    marks: ['bold'],
    block: { type: 'paragraph' },
    quoted: false,
    sourceMode: false,
    inTable: false,
    canUndo: false,
    canRedo: false,
    formats: {},
  },
  openLink: { href: 'https://example.com' },
  openItemLink: { item: 'x', raw: '[[x]]', target: 'x' },
  copy: { text: 'x' },
  titleChanged: { text: 'x' },
  titleVisibility: { visible: true },
  titleFocus: { focused: true },
  findState: { query: 'x', current: 1, total: 1, totalIsAtLeast: true },
  outline: { headings: [{ level: 1, text: 'x' }] },
  headingInView: { index: 0 },
  filesLeftOut: { reason: 'notAPicture' },
  picturesNotPlaced: { pictures: [{ reference: 'x.png', alt: 'x' }] },
}
const items: Samples<ItemRequest> = {
  suggest: { query: 'x', item: 'x' },
  resolve: { item: 'x', links: [{ raw: '[[x]]', target: 'x' }] },
  importPicture: {
    item: 'x',
    data: 'eA==',
    mimeType: 'image/png',
    name: 'x.png',
    earlier: [{ reference: 'y.png', alt: 'y' }],
  },
  exportPicture: { item: 'x', reference: 'x.png' },
}

/** The answers the app reads, typed by the page's own types. */
const answers: Record<string, unknown> = {
  flush: { markdown: 'x', generation: 1, sequence: 1 } satisfies Exclude<
    ReturnType<ItemEditor['flush']>,
    null
  >,
  insertPictures: true satisfies ReturnType<ItemEditor['insertPictures']>,
}

test('the page answers with the fields and value types the list names', () => {
  expect(
    Object.fromEntries(
      Object.entries(list.pageFunctions)
        .filter(([, entry]) => entry.answer !== undefined)
        .map(([name, entry]) => [name, entry.answer]),
    ),
  ).toEqual(answers)
})

test('the page sends the messages the list names, with the fields and value types it names', () => {
  expect(list.host).toEqual(host)
})

test('the page asks the app the requests the list names, with the fields and value types it names', () => {
  expect(list.items).toEqual(items)
})

/** The parameter names of an arrow function, in order. */
function parameters(fn: (...args: never[]) => unknown): string[] {
  const head = fn.toString().split('=>')[0] ?? ''
  return head
    .replace(/[()\s]/g, '')
    .split(',')
    .filter((name) => name !== '')
}

test('window.editor offers the functions the list names, with the parameters it names', () => {
  const offered = pageApi({} as ItemEditor, {} as ItemHeading)
  const functions = Object.entries(offered) as [string, (...args: never[]) => unknown][]
  expect(functions.length).toBeGreaterThan(0)
  expect(Object.fromEntries(functions.map(([name, fn]) => [name, parameters(fn)]))).toEqual(
    Object.fromEntries(
      Object.entries(list.pageFunctions).map(([name, { arguments: names }]) => [name, names]),
    ),
  )
})
