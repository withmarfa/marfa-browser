import { normalizeLinkAddress } from '@withmarfa/inkkit'
import { guardedCommand, type EditorSettings, type FormatCommand, type ItemEditor } from './editor'
import type { HandedOver } from './bridge'
import type { Heading, ItemHeading, TitleShown } from './heading'

/** What the app calls on `window.editor`. `bridge-messages.json` lists each function with its parameter names, in
 *  order, and the app's calls are built from the same names (`EditorPageFunction`). `markdown` is for tests only. */
export interface PageApi {
  load(markdown: string, generation: number, editable: boolean): void
  reload(markdown: string, generation: number, editable: boolean): void
  markdown(): string | null
  flush(expected: number): HandedOver | null | { commandError: string; message: string }
  format(command: FormatCommand, arg: string | number | null, expected: number): void
  focus(): void
  setHostActive(active: boolean): void
  normalizeLinkAddress(input: string): string | null
  undo(expected: number): void
  redo(expected: number): void
  setItem(id: string): void
  linksChanged(): void
  setSettings(settings: EditorSettings): void
  setHeading(heading: Heading): void
  showTitle(text: string, expected: string | null): TitleShown
  flushTitle(): string | null | { commandError: string; message: string }
  focusTitle(from: number, to: number): void
  find(query: string, direction: 'next' | 'previous' | null): void
  closeFind(): void
  setTopInset(inset: number): void
}

/** The functions the app calls, over the editor and the heading. */
export function pageApi(editor: ItemEditor, titleField: ItemHeading): PageApi {
  return {
    load: (markdown, generation, editable) => editor.load(markdown, generation, editable),
    reload: (markdown, generation, editable) => editor.reload(markdown, generation, editable),
    markdown: () => editor.markdown(),
    flush: (expected) => guardedCommand(() => editor.flush(expected)),
    format: (command, arg, expected) =>
      guardedCommand(() => editor.format(command, arg ?? undefined, expected), { retry: true }),
    focus: () => editor.focus(),
    setHostActive: (active) => editor.setHostActive(active),
    normalizeLinkAddress: (input) => normalizeLinkAddress(input) ?? null,
    undo: (expected) => guardedCommand(() => editor.undo(expected)),
    redo: (expected) => guardedCommand(() => editor.redo(expected)),
    setItem: (id) => editor.setItem(id),
    linksChanged: () => editor.linksChanged(),
    setSettings: (settings) => {
      editor.setSettings(settings)
      titleField.setPageWidth(settings.pageWidth)
    },
    setHeading: (heading) => titleField.set(heading),
    showTitle: (text, expected) => titleField.show(text, expected),
    flushTitle: () => titleField.flush(),
    focusTitle: (from, to) => titleField.focus(from, to),
    find: (query, direction) => editor.find(query, direction),
    closeFind: () => editor.closeFind(),
    setTopInset: (inset) => editor.setTopInset(inset),
  }
}
