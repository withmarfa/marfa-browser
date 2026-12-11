import { canOpenLink } from '@withmarfa/inkkit'
import type { CaretState, FoundText, OutlineHeading } from './editor'
import type { Splice } from './page-text'

/** What the page says to the app, through the `host` message handler. `bridge-messages.json` lists each message with a
 *  minimal valid body, and both the page's tests and the app's read it. */
export type EditorMessage =
  | { type: 'ready' }
  | { type: 'error' | 'diagnostic'; message: string }
  /** An input the person made reached folded text, and InkKit dropped it and opened the section. `text` is what they
   *  typed or pasted, which the app keeps where they can get it back; it is empty when InkKit had none to give. */
  | { type: 'hiddenText'; text: string }
  /** The body's whole text, when the app asked for it (`resendText`). */
  | { type: 'changed'; markdown: string; generation: number; sequence: number }
  /** The change to the body since the text the page last told the app of in this showing, which the app applies to
   *  the text it holds. `length` is the whole text's length after it, for the app to check its own against. */
  | ({ type: 'spliced'; generation: number; sequence: number; length: number } & Splice)
  | ({ type: 'state' } & CaretState)
  | { type: 'openLink'; href: string }
  | ({ type: 'openItemLink'; item: string } & LinkRef)
  | { type: 'copy'; text: string }
  /** The person changed the title. `text` is the whole title, byte for byte as the item holds it apart from what they
   *  changed. */
  | { type: 'titleChanged'; text: string }
  /** The title scrolled out of the page's view, or back into it. */
  | { type: 'titleVisibility'; visible: boolean }
  /** What find has found, after each find and after each change to the text while find is open. */
  | ({ type: 'findState' } & FoundText)
  /** The text's headings as InkKit reads them, in order; the panel's outline lists these and goes to one by its index. */
  | { type: 'outline'; headings: OutlineHeading[] }
  /** The index of the heading at the top of the view, or null when none is. */
  | { type: 'headingInView'; index: number | null }

/** What the page tells the app of the body's text. Each report of a showing has the next `sequence`, counted from 0 for
 *  the text the showing loaded, so the app finds a report it missed and asks for the whole text instead. */
export type TextReport = Extract<EditorMessage, { type: 'changed' | 'spliced' }>

/** The body's text the page hands over when the app asks (`flush`), with the `sequence` of the report it stands for and
 *  the number of the showing it was typed into, so text from a showing the app has since replaced is not taken for the
 *  newer text. */
export interface HandedOver {
  markdown: string
  generation: number
  sequence: number
}

/** The authored spelling identifies the binding; decoded parts serve navigation and display. Forward `raw` unchanged
 *  through opening and resolution: Marfa binds each spelling separately, including an alias that repeats the name and
 *  one with a backslash, as a table cell's `[[Plan\|Label]]` has. The page never guesses which item a name means. */
export interface LinkRef {
  raw: string
  target: string
  heading?: string
  alias?: string
}

/** What the page asks of the app's items, through the `items` message handler: names to offer after `[[`, and what
 *  each link of an item names. */
export type ItemRequest =
  | { type: 'suggest'; query: string; item: string }
  | { type: 'resolve'; item: string; links: LinkRef[] }

declare global {
  interface Window {
    webkit?: {
      messageHandlers?: {
        host?: { postMessage(message: EditorMessage): void }
        /** Answers a `suggest` with item names and a `resolve` with `{ missing }` for each link, in the order asked. */
        items?: { postMessage(request: ItemRequest): Promise<unknown> }
      }
    }
  }
}

export function postToHost(message: EditorMessage): void {
  const host = window.webkit?.messageHandlers?.host
  if (host) host.postMessage(message)
  else console.debug('host', message)
}

/** Asks the app to open a web, mail or phone address in the system's own app. InkKit's `canOpenLink` decides what may
 *  be opened, so any other address, such as a `file:` or `javascript:` one in an item, is dropped here. */
export function openLink(href: string): void {
  if (canOpenLink(href)) postToHost({ type: 'openLink', href })
}

/** Item names that answer what was typed after `[[`, in the order to show them. */
export async function suggestItems(query: string, item: string): Promise<string[]> {
  const names = await window.webkit?.messageHandlers?.items?.postMessage({
    type: 'suggest',
    query,
    item,
  })
  return Array.isArray(names) ? names.filter((name) => typeof name === 'string') : []
}

/** Whether each link of the item names no item, in the order asked; null when the app does not answer or the answer
 *  is not one the page can draw from, so the page assumes nothing. */
export async function askLinks(item: string, links: LinkRef[]): Promise<boolean[] | null> {
  const answer: unknown = await window.webkit?.messageHandlers?.items?.postMessage({
    type: 'resolve',
    item,
    links,
  })
  if (!answer || typeof answer !== 'object') return null
  const { links: answers } = answer as { links?: unknown }
  if (!Array.isArray(answers) || answers.length !== links.length) return null
  const missing: boolean[] = []
  for (const entry of answers as unknown[]) {
    if (!entry || typeof entry !== 'object') return null
    const flag = (entry as { missing?: unknown }).missing
    if (typeof flag !== 'boolean') return null
    missing.push(flag)
  }
  return missing
}
