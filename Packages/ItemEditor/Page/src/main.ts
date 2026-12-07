import { normalizeLinkAddress } from '@withmarfa/inkkit'
import '@withmarfa/inkkit/style.css'
import './style.css'
import { openLink, postToHost } from './bridge'
import { ItemEditor, guardedCommand, type EditorSettings, type FormatCommand } from './editor'

declare global {
  interface Window {
    editor: {
      load(markdown: string, generation: number, editable: boolean): void
      reload(markdown: string, generation: number, editable: boolean): void
      markdown(): string | null
      flush(expected?: number): string | null | { commandError: string; message: string }
      format(command: FormatCommand, arg?: string | number, expected?: number): void
      focus(): void
      blurText(expected: number): void
      setHostActive(active: boolean): void
      normalizeLinkAddress(input: string): string | null
      undo(expected?: number): void
      redo(expected?: number): void
      setItem(id: string): void
      linksChanged(): void
      setSettings(settings: EditorSettings): void
    }
  }
}

const root = document.getElementById('editor')
if (!root) throw new Error('editor root missing')

const editor = await ItemEditor.mount(root, {
  changed(markdown, generation) {
    postToHost({ type: 'changed', markdown, generation })
  },
  stateChanged(state) {
    postToHost({ type: 'state', ...state })
  },
  openLink,
  copy(text) {
    postToHost({ type: 'copy', text })
  },
})

window.editor = {
  load: (markdown, generation, editable) => editor.load(markdown, generation, editable),
  reload: (markdown, generation, editable) => editor.reload(markdown, generation, editable),
  markdown: () => editor.markdown(),
  flush: (expected) => guardedCommand(() => editor.flush(expected)),
  format: (command, arg, expected) =>
    guardedCommand(() => editor.format(command, arg ?? undefined, expected), { retry: true }),
  focus: () => editor.focus(),
  blurText: (expected) => {
    if (expected === editor.loadedGeneration) guardedCommand(() => editor.blur(expected))
  },
  setHostActive: (active) => editor.setHostActive(active),
  normalizeLinkAddress: (input) => normalizeLinkAddress(input) ?? null,
  undo: (expected) => guardedCommand(() => editor.undo(expected)),
  redo: (expected) => guardedCommand(() => editor.redo(expected)),
  setItem: (id) => editor.setItem(id),
  linksChanged: () => editor.linksChanged(),
  setSettings: (settings) => editor.setSettings(settings),
}

postToHost({ type: 'ready' })
