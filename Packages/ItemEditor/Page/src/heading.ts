import { openLink, postToHost } from './bridge'

/** A color on a light page and on a dark one, each as `#rrggbbaa`. */
export interface PageColour {
  light: string
  dark: string
}

/** What the heading shows apart from the title, and how it is drawn. The app takes every size and color from its design
 *  tokens, so the page copies none by hand. Sizes are points, which are CSS pixels in the web view.
 *
 *  The app sizes a text to its first line's own height, rounded up to a whole point, plus the line spacing for each
 *  line after it, and draws the first line at the top. CSS gives every line the whole line spacing, with half the
 *  room beyond the font's height above the words. So each style says how far CSS draws the words lower than the app
 *  (`lead`), and how far its box for them ends lower (`foot`, which is less than 0 when it ends higher), and the page
 *  takes both back. */
export interface Heading {
  /** Whether the heading has a title, which an item whose type has no title field does not. */
  title: boolean
  /** What the title's field shows while the title is empty. */
  placeholder: string
  /** When the item was edited or saved, such as "Edited today at 09:14", or null for none. */
  line: string | null
  /** A bookmark's address, as the page opens it and as it shows it, or null for none. */
  link: { href: string; shown: string } | null
  /** The room above the title. */
  topInset: number
  checksSpelling: boolean
  look: {
    title: { size: number; line: number; lead: number; foot: number }
    line: { size: number; line: number; lead: number; foot: number; gap: number }
    link: {
      size: number
      line: number
      lead: number
      foot: number
      gap: number
      icon: string | null
      iconSize: number
      iconGap: number
    }
    text: PageColour
    secondary: PageColour
    placeholder: PageColour
  }
}

/** What became of a title the app asked the page to show in place of another. */
export type TitleShown =
  /** The field shows the app's title. */
  | 'shown'
  /** The person changed the field since the app last heard, so their typing stays. The app has been told of it. */
  | 'typed'
  /** An input method is composing in the field, so it stays as it is until that ends. */
  | 'composing'

const lineBreaks = /\r\n?/g

/** `text` as a `<textarea>` gives it back: every CR and CRLF is an LF. */
export function fieldValue(text: string): string {
  return text.replace(lineBreaks, '\n')
}

/** The exact title after the person changed the field from `before` to `after`.
 *
 *  A `<textarea>` gives its text with every CR and CRLF turned into an LF, so its value is not the title's bytes. Only
 *  what the person changed is taken from the field: the text before and after their change comes from `exact`, the
 *  title as the item holds it, so a line ending they did not touch is the one the item had. */
export function applyEdit(exact: string, before: string, after: string): string {
  if (before === exact) return after
  // Where each character of `before` starts in `exact`, and where `exact` ends.
  const starts: number[] = []
  for (let at = 0; at < exact.length; at++) {
    starts.push(at)
    if (exact[at] === '\r' && exact[at + 1] === '\n') at++
  }
  // The field held something other than this title, so there is nothing of the title to keep around the change.
  if (starts.length !== before.length) return after
  starts.push(exact.length)
  const most = Math.min(before.length, after.length)
  let head = 0
  while (head < most && before[head] === after[head]) head++
  let tail = 0
  while (tail < most - head && before[before.length - 1 - tail] === after[after.length - 1 - tail])
    tail++
  return (
    exact.slice(0, starts[head]) +
    after.slice(head, after.length - tail) +
    exact.slice(starts[before.length - tail])
  )
}

const colour = /^#[0-9a-f]{8}$/i
const isLength = (value: unknown): value is number =>
  typeof value === 'number' && Number.isFinite(value) && value >= 0

/** The item's heading at the top of the page: its title in a field, the line under it and a bookmark's link.
 *
 *  It sits above the text in the page's one scroll container, so it scrolls away with the text. The app holds the
 *  title and saves it: the page tells the app of each change as it is made, and never of a title the person did not
 *  change. */
export class ItemHeading {
  /** The title byte for byte: as the app gave it, then as the person changed it. */
  private exact = ''
  /** What the field held for `exact`. */
  private held = ''
  private composing = false
  /** Whether the person changed the title since the app last showed one. */
  private typed = false
  private wasVisible: boolean | null = null
  private readonly field: HTMLTextAreaElement
  private readonly line: HTMLElement
  private readonly link: HTMLAnchorElement
  private readonly address: HTMLElement

  /** - Parameter onReturn: What Return in the title does: the keyboard goes to the text. */
  constructor(
    private readonly root: HTMLElement,
    private readonly onReturn: () => void,
  ) {
    this.field = root.querySelector('textarea') as HTMLTextAreaElement
    this.line = root.querySelector('.heading-line') as HTMLElement
    this.link = root.querySelector('.heading-link') as HTMLAnchorElement
    this.address = this.link.querySelector('.heading-address') as HTMLElement
    this.field.addEventListener('compositionstart', () => (this.composing = true))
    this.field.addEventListener('compositionend', () => {
      this.composing = false
      this.report()
    })
    this.field.addEventListener('input', (event) => {
      // Text an input method is still composing is not the title yet.
      if (this.composing || (event as InputEvent).isComposing) return
      this.report()
    })
    this.field.addEventListener('focus', () => postToHost({ type: 'titleFocus', focused: true }))
    this.field.addEventListener('blur', () => postToHost({ type: 'titleFocus', focused: false }))
    this.field.addEventListener('keydown', (event) => {
      // WebKit ends a composition before the Return that commits it, and gives that Return the key code 229.
      if (event.key !== 'Enter' || event.isComposing || this.composing || event.keyCode === 229)
        return
      event.preventDefault()
      this.onReturn()
    })
    this.link.addEventListener('click', (event) => {
      event.preventDefault()
      openLink(this.link.href)
    })
    if (typeof ResizeObserver !== 'undefined') new ResizeObserver(() => this.fit()).observe(root)
    if (typeof IntersectionObserver !== 'undefined')
      new IntersectionObserver((entries) => {
        const entry = entries[entries.length - 1]
        // A heading not drawn yet, or drawn with no title, has no title scrolled out of view.
        if (entry && !this.root.hidden && !this.field.hidden) this.seen(entry.isIntersecting)
      }).observe(this.field)
  }

  /** Draws the heading as the app says. It changes no title. */
  set(heading: Heading) {
    const { look } = heading
    const style = this.root.style
    const set = (name: string, value: unknown) => {
      if (isLength(value)) style.setProperty(name, `${value}px`)
    }
    const shift = (name: string, value: unknown) => {
      if (typeof value === 'number' && Number.isFinite(value)) style.setProperty(name, `${value}px`)
    }
    const paint = (name: string, value: PageColour) => {
      if (colour.test(value?.light) && colour.test(value?.dark))
        style.setProperty(name, `light-dark(${value.light}, ${value.dark})`)
    }
    set('--heading-top', heading.topInset)
    set('--heading-title-size', look.title.size)
    set('--heading-title-line', look.title.line)
    shift('--heading-title-lead', look.title.lead)
    shift('--heading-title-foot', look.title.foot)
    set('--heading-line-size', look.line.size)
    set('--heading-line-height', look.line.line)
    shift('--heading-line-lead', look.line.lead)
    shift('--heading-line-foot', look.line.foot)
    set('--heading-line-gap', look.line.gap)
    set('--heading-link-size', look.link.size)
    set('--heading-link-height', look.link.line)
    shift('--heading-link-lead', look.link.lead)
    shift('--heading-link-foot', look.link.foot)
    set('--heading-link-gap', look.link.gap)
    set('--heading-icon-size', look.link.iconSize)
    set('--heading-icon-gap', look.link.iconGap)
    paint('--heading-text', look.text)
    paint('--heading-secondary', look.secondary)
    paint('--heading-placeholder', look.placeholder)
    // Only an image the app drew itself: a `data:` address, which names nothing outside the page.
    if (look.link.icon?.startsWith('data:image/png;base64,'))
      style.setProperty('--heading-icon', `url("${look.link.icon}")`)
    this.field.placeholder = heading.placeholder
    this.field.setAttribute('aria-label', heading.placeholder)
    this.field.spellcheck = heading.checksSpelling
    this.field.hidden = !heading.title
    this.line.textContent = heading.line ?? ''
    this.line.hidden = heading.line === null
    this.link.hidden = heading.link === null
    if (heading.link) {
      this.link.href = heading.link.href
      this.link.title = heading.link.href
      this.address.textContent = heading.link.shown
    }
    this.root.hidden = false
    this.fit()
  }

  /** The column's width, as the Editor settings say, so the title starts where the text does. */
  setPageWidth(width: number) {
    if (isLength(width) && width > 0)
      this.root.style.setProperty('--heading-reading-width', `${width}px`)
    this.fit()
  }

  /** Shows `text` as the title in place of `expected`, the title the app holds.
   *
   *  The app can hold an older title than the field: a change the person just made may still be on its way to it. So
   *  the field takes `text` only while it holds exactly `expected`, or holds nothing the person typed since the app
   *  last showed a title, and the person's typing is never replaced. A title the app showed can differ from
   *  `expected` when the app stopped waiting for the answer to an earlier offer that the field took later. A field
   *  that holds `text` already shows it. With `expected` null the app replaces whatever the field holds, as when the
   *  item first shows or the person asks for the item's own text. */
  show(text: string, expected: string | null): TitleShown {
    if (expected !== null) {
      if (this.composing) return 'composing'
      this.report()
      if (this.typed && this.exact !== expected && this.exact !== text) return 'typed'
    }
    this.exact = text
    this.field.value = text
    this.held = this.field.value
    this.typed = false
    this.field.disabled = false
    this.fit()
    return 'shown'
  }

  /** The title as the person changed it, when the app may not have it yet, or null when they changed nothing since
   *  the app last showed a title. An item opened and left alone has no title to save. While an input method composes,
   *  the title is not settled, and the app asks again. */
  flush(): string | null | { commandError: string; message: string } {
    if (this.composing)
      return { commandError: 'composition', message: 'The title is being composed.' }
    this.report()
    return this.typed ? this.exact : null
  }

  /** Gives the title the keyboard, with the caret or the selection where the app says, counted as the title's text is.
   *  A heading with no title gives the text the keyboard instead. */
  focus(from: number, to: number) {
    if (this.field.hidden) {
      this.onReturn()
      return
    }
    this.field.focus()
    const at = (offset: number) => fieldValue(this.exact.slice(0, offset)).length
    this.field.setSelectionRange(at(from), at(to))
  }

  /** Tells the app of the title when the person changed it. */
  private report() {
    const now = this.field.value
    if (now === this.held) return
    this.exact = applyEdit(this.exact, this.held, now)
    this.held = now
    this.typed = true
    this.fit()
    postToHost({ type: 'titleChanged', text: this.exact })
  }

  /** Makes the field as tall as its lines, so a long title wraps and the text starts under its last line. */
  private fit() {
    this.field.style.height = 'auto'
    this.field.style.height = `${this.field.scrollHeight}px`
  }

  private seen(visible: boolean) {
    if (visible === this.wasVisible) return
    this.wasVisible = visible
    postToHost({ type: 'titleVisibility', visible })
  }
}
