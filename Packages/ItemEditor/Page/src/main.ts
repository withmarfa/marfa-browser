import '@withmarfa/inkkit/style.css'
import './style.css'
import { openLink, postToHost } from './bridge'
import { ItemEditor } from './editor'
import { ItemHeading } from './heading'
import { pageApi, type PageApi } from './page-api'

declare global {
  interface Window {
    editor: PageApi
  }
}

const root = document.getElementById('editor')
if (!root) throw new Error('editor root missing')
const headingRoot = document.getElementById('heading')
if (!headingRoot) throw new Error('heading missing')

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
  outline(headings) {
    postToHost({ type: 'outline', headings })
  },
  headingInView(index) {
    postToHost({ type: 'headingInView', index })
  },
})

const heading = new ItemHeading(headingRoot, () => editor.focus())

window.editor = pageApi(editor, heading)

postToHost({ type: 'ready' })
