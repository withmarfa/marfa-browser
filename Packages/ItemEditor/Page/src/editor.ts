import {
  InkKitEditor,
  InkKitError,
  type CaretState as InkCaret,
  type FindSession,
  type FormatCommand as InkFormat,
  type Heading,
  type TableCommand,
  type WikiLinkReference,
} from '@withmarfa/inkkit'
import {
  askLinks,
  exportPicture,
  importPicture,
  picturePresentation,
  postToHost,
  suggestItems,
  type EditorMessage,
  type HandedOver,
  type LinkRef,
  type TextReport,
} from './bridge'
import { ItemLinkStatus } from './links'
import { splice } from './page-text'

/** How many showings the page replaced it keeps the last text of, for an app that asks again. The app remembers as many. */
const replacedKept = 8

/** A picture was refused and the person told why. InkKit ends a paste on any refusal but `image-unavailable`, so
 *  nothing of the paste goes in. */
export class PictureRefused extends InkKitError {
  constructor() {
    super('image-unsupported', 'The picture was refused.')
  }
}

/** A picture to put in the text, by the reference the app attached it under. */
export interface PlacedPicture {
  reference: string
  alt: string
}

/** The largest picture a paste can carry. Its bytes cross to the app as base64 text, and a JavaScript string holds at
 *  most 2^31 − 1 characters. A dropped file never crosses, so a drop has no limit. */
export const largestPaste = Math.floor((2 ** 31 - 1) / 4) * 3

/** Why files pasted into the text stay out of it. */
export type LeftOut = 'notAPicture' | 'tooLarge' | 'codeBlock' | 'source'

/** Why some of the files a paste into the text carries stay out of it, and whether the rest of the paste goes ahead.
 *  InkKit takes only pictures, and none in a code block or in Markdown source, and leaves the rest out without a word.
 *  A picture too large to cross to the app stops the whole paste, before any picture is attached. A paste of files
 *  that are not pictures, beside text, is the text. A paste into the title is not the editor's. */
export function leftOut(
  data: DataTransfer | null,
  target: EventTarget | null,
  where: { source: boolean; codeBlock: boolean },
): { reason: LeftOut; goesAhead: boolean } | undefined {
  if (!data || (target instanceof Element && target.closest('textarea'))) return undefined
  const files = [...data.files]
  const pictures = files.filter((file) => file.type.startsWith('image/'))
  const carriesText = !!(data.getData('text/plain') || data.getData('text/html'))
  if (pictures.length) {
    if (where.source) return { reason: 'source', goesAhead: carriesText }
    if (where.codeBlock) return { reason: 'codeBlock', goesAhead: carriesText }
    if (pictures.some((picture) => picture.size > largestPaste))
      return { reason: 'tooLarge', goesAhead: false }
  }
  if (!carriesText && pictures.length < files.length)
    return { reason: 'notAPicture', goesAhead: pictures.length > 0 }
  return undefined
}

/** A preview that could not be drawn is a diagnostic for the log, not an error in the person's edit. */
export function isPreviewDiagnostic(error: Error): boolean {
  return (
    error instanceof InkKitError &&
    (error.code === 'diagram-unavailable' || error.code === 'file-unavailable')
  )
}

/** What the app is told of an error InkKit reports through `events.error`. An input the person made (typing, paste,
 *  drop) that would change folded or not-yet-shown text is refused and dropped by InkKit, which opens the section.
 *  The error carries what the person typed or pasted (`refused`), so the app is told it and keeps it where the person
 *  can get it back: the input cannot be replayed. */
export function hostMessage(error: Error): EditorMessage {
  if (error instanceof InkKitError && error.code === 'hidden-text')
    return { type: 'hiddenText', text: error.refused?.markdown ?? error.refused?.text ?? '' }
  return {
    type: isPreviewDiagnostic(error) ? 'diagnostic' : 'error',
    message: error.message,
  }
}

/** Runs a command the app sent. A refusal comes back as `{ commandError, message }`, and the app decides what it means.
 *  Where the command is `retry`, an edit that touched folded or not-yet-shown text (`hidden-text`) is run once more
 *  after the next paint: InkKit has opened the section by then, so the same edit goes through and the person's change
 *  is not lost. The first answer is still the refusal, since the retry has no one to answer to. */
export function guardedCommand<T>(
  action: () => T,
  { retry = false }: { retry?: boolean } = {},
): T | { commandError: string; message: string } {
  try {
    return action()
  } catch (error) {
    if (error instanceof InkKitError) {
      if (retry && error.code === 'hidden-text') {
        requestAnimationFrame(() => requestAnimationFrame(() => guardedCommand(action)))
      }
      // InkKit tells only the caller of a refused edit, so the app is told here, where it tells the person.
      if (error.code === 'preservation') postToHost({ type: 'error', message: error.message })
      return { commandError: error.code, message: error.message }
    }
    throw error
  }
}

export type CaretState = InkCaret & {
  sourceMode: boolean
  inTable: boolean
  canUndo: boolean
  canRedo: boolean
  formats: Record<string, boolean>
}
export type FormatCommand =
  | InkFormat
  | 'heading'
  | 'table'
  | 'addRowAbove'
  | 'addRowBelow'
  | 'addColumnBefore'
  | 'addColumnAfter'
  | 'deleteRow'
  | 'deleteColumn'
  | 'alignColumn'
/** A heading of the text, as InkKit reads it: one in a quote, a callout or a list item too, and an empty one. */
export interface OutlineHeading {
  /** 1 to 6. */
  level: number
  text: string
}
export interface EditorEvents {
  changed(report: TextReport): void
  stateChanged(state: CaretState): void
  openLink(href: string): void
  copy(text: string): void
  found(state: FoundText): void
  /** The text's headings, at most `outlineMost` of them, once it loads and after a pause in changes that changed
   *  them. */
  outline(headings: OutlineHeading[]): void
  /** The index in the outline of the heading at the top of the view, or null when none is, as it changes. */
  headingInView(index: number | null): void
}

/** What a find has found: the words, how many matches the text holds, and which one is selected, from 1, or 0. */
export interface FoundText {
  query: string
  current: number
  total: number
  /** Whether `total` is a floor, because InkKit stopped counting at its cap. */
  totalIsAtLeast: boolean
}
/** The most headings the page tells the app of, as the app's `MarkdownHeadings.most`. */
const outlineMost = 200
/** How long the text rests after a change before the page reads its outline again, in milliseconds. */
export const outlinePause = 300
/** How often the page looks for the heading in view while the text scrolls, in milliseconds. */
const headingInViewPause = 100
const tables: Partial<Record<FormatCommand, TableCommand>> = {
  table: 'insert',
  addRowAbove: 'addRowBefore',
  addRowBelow: 'addRowAfter',
  addColumnBefore: 'addColumnBefore',
  addColumnAfter: 'addColumnAfter',
  deleteRow: 'deleteRow',
  deleteColumn: 'deleteColumn',
}

/** The names of items to offer after `[[`, unless the person has typed past the request. */
export function wikiSuggest(
  query: string,
  context: { documentId: string; signal: AbortSignal },
): Promise<string[]> {
  return context.signal.aborted ? Promise.resolve([]) : suggestItems(query, context.documentId)
}

/** A link as the app tells links apart: the alias is what the link shows beyond its name and heading. */
export function linkRef(reference: WikiLinkReference): LinkRef {
  const shown = reference.fragment ? `${reference.target}#${reference.fragment}` : reference.target
  return {
    raw: reference.raw,
    target: reference.target,
    ...(reference.fragment ? { heading: reference.fragment } : {}),
    ...(reference.label !== shown ? { alias: reference.label } : {}),
  }
}

/** How the person set an item's text in the Editor settings. The app has already checked each family against the fonts
 *  on the Mac, so a family here is installed, and null is the Mac's own font. */
export interface EditorSettings {
  font: string | null
  codeFont: string | null
  /** Points, which are CSS pixels in the web view. */
  textSize: number
  /** The column's width in points. */
  pageWidth: number
  checksSpelling: boolean
  smartQuotes: boolean
  continuesLists: boolean
  /** The color a highlight is drawn in, on a light page and on a dark one, each as `#rrggbbaa`. */
  highlight: { light: string; dark: string }
}

/** A CSS `font-family` for one family, quoted and escaped so it can only ever be a name, with a generic fallback. Null
 *  is the Mac's own font: the system font for text, the system's monospaced font for code. */
export function fontFamily(family: string | null, role: 'text' | 'code'): string {
  const generic = role === 'text' ? 'sans-serif' : 'monospace'
  if (family === null) return `${role === 'text' ? '-apple-system' : 'ui-monospace'}, ${generic}`
  const quoted = family
    .replace(/[\\"]/g, (character) => '\\' + character)
    .replace(
      /[\u0000-\u001f\u007f]/g,
      (character) => '\\' + character.charCodeAt(0).toString(16) + ' ',
    )
  return `"${quoted}", ${generic}`
}

const isLength = (value: number) => Number.isFinite(value) && value > 0
const isColour = (value: unknown): value is string =>
  typeof value === 'string' && /^#[0-9a-f]{8}$/i.test(value)

/** The heading text as a link names it: compared ignoring case and the spacing around and inside it. */
function headingKey(text: string): string {
  return text.trim().replace(/\s+/g, ' ').toLowerCase()
}

/** The heading the panel's outline means by its position among the headings and its text: the one at `index` when it
 *  reads `text`, or else the first that does, since the text may have changed since the app read it. */
function chooseHeading<H extends { text: string }>(
  headings: readonly H[],
  index: number,
  text: string,
): H | undefined {
  const wanted = headingKey(text)
  const at = headings[index]
  if (at && headingKey(at.text) === wanted) return at
  return headings.find((heading) => headingKey(heading.text) === wanted)
}

/** The app bridge uses only InkKit's public facade; the app keeps the save policy. */
export class ItemEditor {
  private engine!: InkKitEditor
  private finder?: FindSession
  private generation = 0
  /** The pictures the running paste or drop has attached, by the signal InkKit gives that one import. InkKit runs
   *  one at a time. */
  private importing?: {
    signal: AbortSignal
    pictures: PlacedPicture[]
    asking: boolean
    /** The text as it stood when the import began. */
    before: string
  }
  private item = ''
  /** The latest text the engine reported or was given, which a paste in progress keeps from being read. */
  private known = ''
  private links!: ItemLinkStatus
  /** The text the app was last told of in this showing, and the number of that report. */
  private reported = ''
  private sequence = 0
  /** The last text the app was told of in each showing the page replaced, and the number of that report. */
  private replaced = new Map<number, { text: string; sequence: number }>()
  private original = ''
  private pendingChanged?: { text: string; generation: number }
  private replacement = 0
  private root!: HTMLElement
  private settingsRequest = 0
  private outlineTimer?: ReturnType<typeof setTimeout>
  private sentOutline = ''
  /** How many headings the text held when the page last read its outline. */
  private headingCount = 0
  private sentHeadingInView: number | null | undefined
  private lookingForHeading = false
  /** The heading the outline last went to, and where that left the page. */
  private wentTo?: { index: number; scrollY: number }
  private constructor(private events: EditorEvents) {}

  static async mount(root: HTMLElement, events: EditorEvents): Promise<ItemEditor> {
    const host = new ItemEditor(events)
    host.root = root
    host.links = new ItemLinkStatus(askLinks, (targets) => host.drawLinksAgain(targets))
    host.engine = await InkKitEditor.mount(
      root,
      {
        changed({ text, generation }) {
          host.known = text
          host.pendingChanged = { text, generation }
          queueMicrotask(() => host.flushChanges())
          clearTimeout(host.outlineTimer)
          host.outlineTimer = setTimeout(() => host.sendOutline(), outlinePause)
        },
        commandStateChanged(state) {
          if (!state.pending) host.settleImport()
          events.stateChanged({
            ...state.caret,
            sourceMode: state.mode === 'source',
            inTable: !!state.table,
            canUndo: state.commands.undo,
            canRedo: state.commands.redo,
            formats: state.commands.format,
          })
        },
        openLink: events.openLink,
        copy: events.copy,
        error(error) {
          if (!(error instanceof PictureRefused)) postToHost(hostMessage(error))
        },
      },
      {
        // A pasted picture goes to the app, which adds it to the item's attachments and gives the reference to write
        // into the text. The app shows each picture from its own scheme. Pictures dropped from Finder the app takes
        // itself and puts in with `insertPictures`, since InkKit imports only drops that carry HTML. No `files`
        // adapter: any other embed stays the Markdown the item holds. Because the wiki link adapter below is set, a
        // link typed in full, such as `[[Note]]`, becomes a link and is saved as typed.
        images: {
          presentation: picturePresentation,
          async importImage(image, context) {
            if (host.importing?.signal !== context.signal) {
              host.importing = {
                signal: context.signal,
                pictures: [],
                asking: false,
                before: host.known,
              }
            }
            const batch = host.importing
            // Checked before the bytes are encoded, which is what fails past the limit.
            if (image.bytes.length > largestPaste) {
              postToHost({ type: 'filesLeftOut', reason: 'tooLarge' })
              throw new PictureRefused()
            }
            batch.asking = true
            let reference: string | null
            try {
              reference = await importPicture(context.documentId, image, [...batch.pictures])
            } finally {
              batch.asking = false
            }
            if (reference === null) {
              // The app has told the person of the pictures this import attached before.
              if (host.importing === batch) host.importing = undefined
              throw new PictureRefused()
            }
            batch.pictures.push({ reference, alt: image.filename ?? '' })
            // An import InkKit cancelled meanwhile has ended, and this picture will not go in.
            if (context.signal.aborted) host.settleImport(batch)
            return { reference }
          },
          exportImage: (reference, context) => exportPicture(context.documentId, reference),
        },
        wikiLinks: {
          // The app matches names against its items; a request the person has typed past is not sent.
          suggest: wikiSuggest,
          // The app tells which names no item answers to, and InkKit draws those links as missing.
          resolve: (reference, context) =>
            host.links.status(linkRef(reference), context.documentId),
          // A link to this item's own heading is the page's to follow. Any other names an item, which only the
          // app can find, so the app opens it. Command-click, or Enter or Space on the focused link, reaches here
          // with the link's authored `raw` (see `LinkRef`).
          open(reference, context) {
            if (!reference.target) {
              if (reference.fragment) host.revealHeading(reference.fragment)
              return
            }
            postToHost({ type: 'openItemLink', item: context.documentId, ...linkRef(reference) })
          },
        },
        slashMenu: { enabled: true },
      },
    )
    host.engine.setViewport({ scrollContainer: document.body })
    root.addEventListener(
      'paste',
      (event) => {
        const left = leftOut(event.clipboardData, event.target, host.caretPlace())
        if (!left) return
        postToHost({ type: 'filesLeftOut', reason: left.reason })
        // With nothing to put in, InkKit would replace the selection with nothing.
        if (!left.goesAhead) {
          event.preventDefault()
          event.stopPropagation()
        }
      },
      true,
    )
    // Captured, since a scroll of an element does not bubble.
    document.addEventListener('scroll', () => host.lookForHeadingInView(), {
      capture: true,
      passive: true,
    })
    return host
  }

  /** Tells the app the text's headings, when they differ from the ones it was told last. */
  private sendOutline() {
    clearTimeout(this.outlineTimer)
    this.outlineTimer = undefined
    let headings: readonly Heading[]
    try {
      headings = this.engine.headings(this.generation)
    } catch (error) {
      // A page with no text, or one that has ended, has no outline to tell.
      if (error instanceof InkKitError) return
      throw error
    }
    this.headingCount = headings.length
    const outline = headings.slice(0, outlineMost).map(({ level, text }) => ({ level, text }))
    const key = JSON.stringify(outline)
    if (key !== this.sentOutline) {
      this.sentOutline = key
      this.events.outline(outline)
    }
    this.sendHeadingInView()
  }

  private lookForHeadingInView() {
    if (this.lookingForHeading) return
    this.lookingForHeading = true
    setTimeout(() => {
      this.lookingForHeading = false
      this.sendHeadingInView()
    }, headingInViewPause)
  }

  /** Tells the app which heading is at the top of the view when that changed: the last one drawn above a line a
   *  quarter of the way down, or above the bottom of the view once the text is scrolled to its end, since a heading
   *  there can never reach the line. A heading the outline went to stays the one until the page scrolls, since one
   *  near the end of the text cannot reach the top. The headings drawn stand for the outline only while there are as
   *  many of them, so an edit the outline has not caught up with, or source mode, which draws none, marks none. */
  private sendHeadingInView() {
    const drawn = this.root.querySelectorAll('.ProseMirror :is(h1, h2, h3, h4, h5, h6)')
    let index: number | null = null
    if (this.wentTo && this.wentTo.scrollY !== window.scrollY) this.wentTo = undefined
    if (drawn.length !== this.headingCount) {
      this.wentTo = undefined
    } else if (this.wentTo) {
      index = this.wentTo.index
    } else {
      const end = window.scrollY + window.innerHeight >= document.documentElement.scrollHeight - 1
      const line = end ? window.innerHeight : window.innerHeight / 4
      for (const [at, heading] of drawn.entries()) {
        const rect = heading.getBoundingClientRect()
        // A heading in a folded section is not drawn.
        if (rect.height === 0) continue
        if (rect.top > line) break
        index = at
      }
    }
    if (index !== null && index >= outlineMost) index = null
    if (index === this.sentHeadingInView) return
    this.sentHeadingInView = index
    this.events.headingInView(index)
  }

  /** Sets the item's text as the person chose in the Editor settings. The fonts, size and width are the engine's
   *  styling tokens, and the highlight's color is the page's own variable, since InkKit has no token for it: each
   *  changes only how the text is drawn. Smart quotes and dashes, and continuing a list on
   *  Return, are InkKit's input preferences: they act only on what the person types as they type it, never on text
   *  loaded, pasted or already in the item. */
  setSettings(settings: EditorSettings) {
    const style = this.root.style
    style.setProperty('--inkkit-font-family', fontFamily(settings.font, 'text'))
    style.setProperty('--inkkit-monospace-font', fontFamily(settings.codeFont, 'code'))
    if (isLength(settings.textSize))
      style.setProperty('--inkkit-font-size', `${settings.textSize}px`)
    if (isLength(settings.pageWidth))
      style.setProperty('--inkkit-reading-width', `${settings.pageWidth}px`)
    const highlight = settings.highlight
    if (isColour(highlight?.light) && isColour(highlight?.dark))
      style.setProperty('--marfa-highlight', `light-dark(${highlight.light}, ${highlight.dark})`)
    const preferences = {
      spellcheck: settings.checksSpelling,
      smartPunctuation: settings.smartQuotes,
      continueLists: settings.continuesLists,
    }
    const request = ++this.settingsRequest
    const apply = () => {
      if (request !== this.settingsRequest) return
      try {
        this.engine.setTextInputPreferences(preferences)
      } catch (error) {
        // InkKit takes no new preferences while the person composes text; they are set once that ends.
        if (error instanceof InkKitError && error.code === 'composition') {
          setTimeout(apply, 50)
          return
        }
        throw error
      }
    }
    apply()
  }

  setItem(id: string) {
    this.item = id
  }

  /** The app's items changed: which items the links name is asked again. */
  linksChanged() {
    this.links.refresh()
  }

  /** Draws the links to these items again, after the app's answer for them changed. A page with no document yet, or
   *  one that has ended, draws nothing, and each link it draws later is drawn from the answers held.
   *  `refreshReferences` changes no text, so this works in a read-only item and during composition. */
  private drawLinksAgain(targets: string[]) {
    try {
      this.engine.refreshReferences(targets)
    } catch (error) {
      if (!(error instanceof InkKitError)) throw error
    }
  }

  /** Moves to the heading of the item on the page that has this text. Whether there was one. */
  revealHeading(text: string, expected = this.generation): boolean {
    const wanted = headingKey(text)
    const heading = this.engine
      .headings(expected)
      .find((entry) => headingKey(entry.text) === wanted)
    if (!heading) return false
    this.engine.navigateHeading(heading)
    // InkKit puts the caret in the heading and leaves the scrolling to ProseMirror's scroll to selection, which is
    // skipped while the page holds no DOM selection, so the page reveals the caret itself.
    const snapshot = this.engine.textSnapshot(expected)
    const at = snapshot.selection.from
    this.engine.revealTextRange({ snapshotId: snapshot.snapshotId, from: at, to: at })
    return true
  }

  /** Scrolls the heading the outline chose (`chooseHeading`) to the top and puts the caret at its start, opening a
   *  folded section that holds it. Whether there was one. */
  goToHeading(index: number, text: string): boolean {
    const headings = this.engine.headings(this.generation)
    const heading = chooseHeading(headings, index, text)
    if (!heading || !this.engine.navigateHeading(heading, { align: 'start' })) return false
    this.wentTo = { index: headings.indexOf(heading), scrollY: window.scrollY }
    this.sendHeadingInView()
    return true
  }

  private flushChanges() {
    const pending = this.pendingChanged
    this.pendingChanged = undefined
    // A change from a showing the page has since replaced is in the text `replace` reported before it loaded.
    if (pending?.generation === this.generation) this.report(pending.text)
  }

  /** Tells the app of `text`, the showing's text now, as the change from the text it was last told of. */
  private report(text: string) {
    if (text === this.reported) return
    const change = splice(this.reported, text)
    this.reported = text
    this.events.changed({
      type: 'spliced',
      generation: this.generation,
      sequence: ++this.sequence,
      length: text.length,
      ...change,
    })
  }

  /** Sends the whole text of showing `expected`, for an app that could not apply a change it was sent. For a showing
   *  the page has replaced, that is the last text it told the app of, if it still keeps it. */
  resendText(expected: number) {
    const resend = () => {
      if (expected !== this.generation) {
        const last = this.replaced.get(expected)
        if (last)
          this.events.changed({
            type: 'changed',
            markdown: last.text,
            generation: expected,
            sequence: last.sequence,
          })
        return
      }
      try {
        const { text } = this.snapshot(expected)
        if (this.pendingChanged?.generation === expected) this.pendingChanged = undefined
        this.reported = text
        this.events.changed({
          type: 'changed',
          markdown: text,
          generation: expected,
          sequence: ++this.sequence,
        })
      } catch (error) {
        if (
          error instanceof InkKitError &&
          (error.code === 'composition' || error.code === 'operation-pending')
        ) {
          setTimeout(resend, 50)
          return
        }
        throw error
      }
    }
    resend()
  }

  private replace(text: string, generation: number, editable: boolean, reload: boolean) {
    const request = ++this.replacement
    const documentId = this.item
    const apply = () => {
      if (request !== this.replacement) return
      try {
        this.flushChanges()
        // Text the person typed that was not reported yet goes to the app before the page takes other text.
        if (this.generation) this.report(this.snapshot().text)
        const input = { documentId, generation, format: 'md' as const, text }
        if (reload) this.engine.reloadDocument(input)
        else this.engine.loadDocument(input)
        this.engine.setEditable(editable)
        if (this.generation) {
          this.replaced.set(this.generation, { text: this.reported, sequence: this.sequence })
          for (const kept of this.replaced.keys())
            if (kept <= this.generation - replacedKept) this.replaced.delete(kept)
        }
        this.generation = generation
        this.known = text
        this.reported = text
        this.sequence = 0
        this.original = text
        if (!reload) window.scrollTo(0, 0)
        this.sendOutline()
      } catch (error) {
        if (
          error instanceof InkKitError &&
          (error.code === 'composition' || error.code === 'operation-pending')
        ) {
          setTimeout(apply, 50)
          return
        }
        throw error
      }
    }
    apply()
  }

  load(text: string, generation: number, editable = true) {
    this.replace(text, generation, editable, false)
  }

  reload(text: string, generation: number, editable = true) {
    this.replace(text, generation, editable, true)
  }

  setEditable(editable: boolean) {
    this.engine.setEditable(editable)
  }

  snapshot(expected = this.generation) {
    return this.engine.snapshot(expected)
  }

  /** The text as it now stands, or null when it is the text the page was given: an item opened and left alone has
   *  nothing to save. */
  markdown(): string | null {
    const snapshot = this.snapshot()
    return snapshot.text === this.original ? null : snapshot.text
  }

  /** Replaces the whole text as one step the person can undo, as an edit does. For tests. */
  replaceSource(text: string, expected = this.generation): boolean {
    return this.engine.replaceSource(text, expected)
  }

  /** The whole text, with the showing it was typed into, or null when the app holds it already: when nothing was typed
   *  since the report the app last applied, numbered `sequence`. */
  flush(expected = this.generation, sequence = this.sequence): HandedOver | null {
    // A later load or reload reported this generation's text before it replaced it.
    if (expected < this.generation) return null
    const { text, generation } = this.snapshot(expected)
    if (this.pendingChanged?.generation === expected) this.pendingChanged = undefined
    if (text !== this.reported) {
      this.reported = text
      this.sequence++
    } else if (sequence === this.sequence) return null
    return { markdown: text, generation, sequence: this.sequence }
  }

  focus() {
    this.engine.focus()
  }

  /** Where the caret is, for what a paste of pictures can do there. */
  private caretPlace(): { source: boolean; codeBlock: boolean } {
    try {
      const state = this.engine.commandState()
      // InkKit holds a preserved Markdown block as code but reports it as a paragraph.
      const anchor = window.getSelection()?.anchorNode
      const literal = !!(anchor instanceof Element ? anchor : anchor?.parentElement)?.closest(
        'pre.inkkit-literal-markdown',
      )
      return {
        source: state.mode === 'source',
        codeBlock: state.caret.block.type === 'codeBlock' || literal,
      }
    } catch {
      return { source: false, codeBlock: false }
    }
  }

  /** Ends the record of the last import once InkKit has finished it, however it ended. The app is told of each picture
   *  the import attached that the text does not hold, so the person gets its embed. */
  private settleImport(batch = this.importing) {
    // A picture the app is attaching is settled once it answers.
    if (!batch || batch.asking) return
    let text: string
    try {
      text = this.engine.snapshot().text
    } catch {
      return
    }
    if (this.importing === batch) this.importing = undefined
    // A picture is placed when its embed is in the text more often than before the paste: the text may already hold
    // the same path, such as an earlier embed of an attachment since removed.
    const count = (of: string, reference: string) => of.split(`](${reference})`).length - 1
    const missing = batch.pictures.filter(
      (picture) =>
        batch.before === null ||
        count(text, picture.reference) <= count(batch.before, picture.reference),
    )
    if (missing.length) postToHost({ type: 'picturesNotPlaced', pictures: missing })
  }

  /** Puts pictures the app has attached into the text where they were dropped, at `x` and `y` in the page's view.
   *  Whether they went in: in Markdown source, they do not. */
  insertPictures(
    pictures: PlacedPicture[],
    x: number,
    y: number,
    expected = this.generation,
  ): boolean {
    return this.engine.insertImages(pictures, { clientX: x, clientY: y }, expected)
  }

  /** Native window activation, forwarded to InkKit, which paints the selection from
   *  `--inkkit-selection-background` and `--inkkit-inactive-selection-background`. This changes no focus, text or
   *  history. */
  setHostActive(active: boolean) {
    this.engine.setHostActive(active)
  }

  /** Highlights every match of `query` and selects one: the first at or after the selection for new words, or the
   *  next or previous one, wrapping at the ends. An empty query clears the highlights. Find selects and highlights
   *  only, so it never changes the text, and it takes no generation: it works on whatever text the page shows, and
   *  InkKit finds again after each change and reports the new count through `found`. */
  find(query: string, direction: 'next' | 'previous' | null) {
    this.finder ??= this.engine.findSession(({ query, current, total, capped }) =>
      this.events.found({ query, current, total, totalIsAtLeast: capped }),
    )
    if (query) this.finder.find(query, direction ? { direction } : undefined)
    else this.finder.clear()
  }

  /** Closes find: its highlights go, and the selected match stays selected. */
  closeFind() {
    this.finder?.close()
    this.finder = undefined
  }

  /** The height at the top of the window that the app's own controls cover, such as the find bar, so a match find
   *  selects is never brought into view beneath them. */
  setTopInset(top: number) {
    this.engine.setViewport({ scrollContainer: document.body, insets: { top } })
  }

  undo(expected = this.generation) {
    this.engine.undo(expected)
  }

  redo(expected = this.generation) {
    this.engine.redo(expected)
  }

  format(command: FormatCommand, arg?: string | number, expected = this.generation) {
    const table =
      command === 'alignColumn'
        ? ({ left: 'alignLeft', center: 'alignCenter', right: 'alignRight' } as const)[
            arg as 'left' | 'center' | 'right'
          ]
        : tables[command]
    if (table) return this.engine.table(table, undefined, expected)
    // Link takes the address to set, and with none takes the link off.
    if (command === 'link')
      return this.engine.format(
        'link',
        typeof arg === 'string' ? { destination: arg } : undefined,
        expected,
      )
    return this.engine.format(
      (command === 'heading' ? 'heading' + arg : command) as InkFormat,
      undefined,
      expected,
    )
  }

  destroy() {
    clearTimeout(this.outlineTimer)
    this.links.end()
    this.replacement++
    this.settingsRequest++
    return this.engine.destroy()
  }
}
