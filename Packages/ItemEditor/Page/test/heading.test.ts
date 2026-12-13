import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import type { EditorMessage } from '../src/bridge'
import { ItemHeading, applyEdit, fieldValue, type Heading } from '../src/heading'

const look: Heading['look'] = {
  title: { size: 26, line: 32, lead: 0.69, foot: 0.31 },
  line: { size: 12, line: 15, lead: 0.43, foot: -0.43, gap: 6 },
  link: {
    size: 13,
    line: 16,
    lead: 0.25,
    foot: -0.25,
    gap: 16,
    icon: null,
    iconSize: 12,
    iconGap: 8,
  },
  text: { light: '#1d1d1fff', dark: '#f5f5f7ff' },
  secondary: { light: '#6e6e73ff', dark: '#98989dff' },
  placeholder: { light: '#aeaeb2ff', dark: '#636366ff' },
}
const plain: Heading = {
  title: true,
  placeholder: 'Title',
  line: 'Edited today at 09:14',
  link: null,
  topInset: 32,
  checksSpelling: true,
  look,
}

let posted: EditorMessage[] = []
let returns = 0
let root: HTMLElement
let field: HTMLTextAreaElement
let heading: ItemHeading

beforeEach(() => {
  posted = []
  returns = 0
  window.webkit = { messageHandlers: { host: { postMessage: (message) => posted.push(message) } } }
  root = document.createElement('header')
  root.hidden = true
  root.innerHTML =
    '<textarea rows="1" disabled></textarea><p class="heading-line" hidden></p>' +
    '<a class="heading-link" hidden><span class="heading-icon"></span><span class="heading-address"></span></a>'
  document.body.append(root)
  field = root.querySelector('textarea') as HTMLTextAreaElement
  heading = new ItemHeading(root, () => returns++)
})

afterEach(() => {
  root.remove()
  delete window.webkit
})

/** Changes the field as the person does: the text from `from` to `to` becomes `text`. */
function type(text: string, from = field.value.length, to = from) {
  field.setRangeText(text, from, to, 'end')
  field.dispatchEvent(new InputEvent('input', { inputType: 'insertText', data: text }))
}

const titles = () =>
  posted.flatMap((message) => (message.type === 'titleChanged' ? [message.text] : []))

// MARK: The title's bytes

test('a field gives a CR and a CRLF back as an LF, so its value is not the title', () => {
  expect(fieldValue('a\r\nb\rc\nd')).toBe('a\nb\nc\nd')
})

test('a change in the middle leaves every line ending the person did not touch as the item had it', () => {
  const exact = 'One\r\ntwo\rthree\nfour  '
  const before = fieldValue(exact)
  const at = before.indexOf('two') + 1
  const after = before.slice(0, at) + 'X' + before.slice(at)
  expect(applyEdit(exact, before, after)).toBe('One\r\ntXwo\rthree\nfour  ')
})

test('a change beside a CRLF keeps both of its bytes', () => {
  const exact = 'a\r\nb'
  expect(applyEdit(exact, 'a\nb', 'aX\nb')).toBe('aX\r\nb')
  expect(applyEdit(exact, 'a\nb', 'a\nXb')).toBe('a\r\nXb')
  // The person took the line break out, so it goes.
  expect(applyEdit(exact, 'a\nb', 'ab')).toBe('ab')
})

test('a title with no CR is the field’s own text', () => {
  expect(applyEdit('Plain  ', 'Plain  ', 'Plain  title  ')).toBe('Plain  title  ')
})

test('a character keeps how it is composed, and trailing spaces stay', () => {
  const composed = 'Café  '
  const decomposed = 'Café  '
  heading.show(decomposed, null)
  type('!', 2, 2)
  expect(titles()).toEqual(['Ca!fé  '])
  heading.show(composed, null)
  type('?', 0, 0)
  expect(titles()).toEqual(['Ca!fé  ', '?Café  '])
})

test('a title with CR and CRLF, changed in the middle, reaches the app changed only where the person typed', () => {
  heading.show('One\r\ntwo\rthree  ', null)
  const at = field.value.indexOf('three')
  type('X', at, at)
  expect(titles()).toEqual(['One\r\ntwo\rXthree  '])
  // A second change builds on the exact title, not on the field's text.
  type('Y', 0, 0)
  expect(titles()[1]).toBe('YOne\r\ntwo\rXthree  ')
})

// MARK: What is posted, and when

test('a title that is shown and left alone posts nothing and hands nothing over', () => {
  heading.show('Untouched\r\ntitle ', null)
  heading.set(plain)
  field.dispatchEvent(new InputEvent('input'))
  field.dispatchEvent(new Event('blur'))
  expect(posted).toEqual([{ type: 'titleFocus', focused: false }])
  expect(heading.flush()).toBeNull()
})

test('each change is posted at once, with the whole title', () => {
  heading.show('Lisbon', null)
  type(' in May')
  type('!')
  expect(titles()).toEqual(['Lisbon in May', 'Lisbon in May!'])
  expect(heading.flush()).toBe('Lisbon in May!')
})

test('text an input method is composing is not posted until it is committed', () => {
  heading.show('', null)
  field.dispatchEvent(new CompositionEvent('compositionstart'))
  field.value = 'ni'
  field.dispatchEvent(new InputEvent('input', { isComposing: true }))
  expect(posted).toEqual([])
  expect(heading.flush()).toEqual({ commandError: 'composition', message: expect.any(String) })
  field.value = '你'
  field.dispatchEvent(new CompositionEvent('compositionend'))
  expect(titles()).toEqual(['你'])
  // WebKit's own input event for the commit, in whichever order it comes, posts nothing more.
  field.dispatchEvent(new InputEvent('input'))
  expect(titles()).toEqual(['你'])
  expect(heading.flush()).toBe('你')
})

test('Return moves to the text and adds no line to the title', () => {
  heading.show('Title', null)
  const event = new KeyboardEvent('keydown', { key: 'Enter', cancelable: true })
  field.dispatchEvent(event)
  expect(event.defaultPrevented).toBe(true)
  expect(returns).toBe(1)
  expect(posted).toEqual([])
  // Return that commits an input method's text is the input method's.
  field.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', isComposing: true }))
  expect(returns).toBe(1)
  // WebKit ends the composition before the Return that commits it, and marks that Return with key code 229.
  field.dispatchEvent(new CompositionEvent('compositionstart'))
  field.dispatchEvent(new CompositionEvent('compositionend'))
  const committing = new KeyboardEvent('keydown', { key: 'Enter', keyCode: 229, cancelable: true })
  field.dispatchEvent(committing)
  expect(committing.defaultPrevented).toBe(false)
  expect(returns).toBe(1)
})

// MARK: A title from the app

test('the app’s title replaces the field’s while the field holds the title the app has', () => {
  heading.show('Old', null)
  expect(heading.show('From elsewhere', 'Old')).toBe('shown')
  expect(field.value).toBe('From elsewhere')
  expect(posted).toEqual([])
})

test('a change made elsewhere never replaces typing the app has not heard of yet', () => {
  heading.show('Old', null)
  // The person typed, and the field has not said so yet: the page still has the change to report.
  field.setRangeText(' typed', 3, 3, 'end')
  expect(heading.show('From elsewhere', 'Old')).toBe('typed')
  expect(field.value).toBe('Old typed')
  // The app is told before it gets its answer.
  expect(titles()).toEqual(['Old typed'])
})

test('a field that already shows the offered title has shown it', () => {
  heading.show('Old', null)
  // An earlier offer reached the field after the app stopped waiting for its answer.
  expect(heading.show('From elsewhere', 'Old')).toBe('shown')
  expect(heading.show('From elsewhere', 'Old')).toBe('shown')
  expect(field.value).toBe('From elsewhere')
  expect(posted).toEqual([])
})

test('a title the app showed, answered too late for the app, gives way to a newer one', () => {
  heading.show('Old', null)
  // The app stopped waiting for this answer, so it still holds 'Old'.
  expect(heading.show('From elsewhere', 'Old')).toBe('shown')
  expect(heading.show('Newer', 'Old')).toBe('shown')
  expect(field.value).toBe('Newer')
  expect(posted).toEqual([])
})

test('typing over a title the app showed too late is not replaced', () => {
  heading.show('Old', null)
  expect(heading.show('From elsewhere', 'Old')).toBe('shown')
  field.setRangeText(' typed', 14, 14, 'end')
  expect(heading.show('Newer', 'Old')).toBe('typed')
  expect(field.value).toBe('From elsewhere typed')
  expect(titles()).toEqual(['From elsewhere typed'])
})

test('typing the app already heard of is not replaced either', () => {
  heading.show('Old', null)
  type('!')
  expect(heading.show('From elsewhere', 'Old')).toBe('typed')
  expect(field.value).toBe('Old!')
})

test('a title is not replaced while an input method composes in it', () => {
  heading.show('Old', null)
  field.dispatchEvent(new CompositionEvent('compositionstart'))
  expect(heading.show('From elsewhere', 'Old')).toBe('composing')
  expect(field.value).toBe('Old')
})

test('the person’s own choice to show the item’s title replaces what they typed', () => {
  heading.show('Old', null)
  type(' typed')
  expect(heading.show('The item’s', null)).toBe('shown')
  expect(field.value).toBe('The item’s')
  expect(heading.flush()).toBeNull()
})

test('the field takes no typing until the app shows a title', () => {
  expect(field.disabled).toBe(true)
  heading.show('', null)
  expect(field.disabled).toBe(false)
})

// MARK: The rest of the heading

test('the heading shows the line and the link the app gives, and hides what it does not', () => {
  heading.set({
    ...plain,
    link: { href: 'https://carris.pt/en/tram-28', shown: 'carris.pt/en/tram-28' },
  })
  expect(root.hidden).toBe(false)
  expect(field.placeholder).toBe('Title')
  expect(field.getAttribute('aria-label')).toBe('Title')
  expect(root.querySelector('.heading-line')?.textContent).toBe('Edited today at 09:14')
  expect(root.querySelector('.heading-address')?.textContent).toBe('carris.pt/en/tram-28')
  expect(root.style.getPropertyValue('--heading-title-size')).toBe('26px')
  expect(root.style.getPropertyValue('--heading-text')).toBe('light-dark(#1d1d1fff, #f5f5f7ff)')

  heading.set({ ...plain, line: null })
  expect((root.querySelector('.heading-line') as HTMLElement).hidden).toBe(true)
  expect((root.querySelector('.heading-link') as HTMLElement).hidden).toBe(true)

  // An item whose type has no title field has no title, and the keyboard goes to the text.
  heading.set({ ...plain, title: false })
  expect(field.hidden).toBe(true)
  heading.focus(0, 0)
  expect(returns).toBe(1)
})

test('a click on the link asks the app to open it, and the page goes nowhere', () => {
  heading.set({ ...plain, link: { href: 'https://carris.pt/en/tram-28', shown: 'carris.pt' } })
  const click = new MouseEvent('click', { cancelable: true, bubbles: true })
  root.querySelector('.heading-link')?.dispatchEvent(click)
  expect(click.defaultPrevented).toBe(true)
  expect(posted).toEqual([{ type: 'openLink', href: 'https://carris.pt/en/tram-28' }])
})

test('a color that is not a color and an image that is not the app’s own are not drawn', () => {
  heading.set({
    ...plain,
    look: {
      ...look,
      text: { light: 'red; background: url(x)', dark: '#000000ff' },
      link: { ...look.link, icon: 'https://example.com/x.png' },
    },
  })
  expect(root.style.getPropertyValue('--heading-text')).toBe('')
  expect(root.style.getPropertyValue('--heading-icon')).toBe('')
})

test('the title takes the keyboard with the caret where the app says, counted in the title’s own text', () => {
  heading.show('a\r\nbcd', null)
  const focus = vi.spyOn(field, 'focus')
  heading.focus(4, 5)
  expect(focus).toHaveBeenCalled()
  // The CRLF is one character of the field.
  expect([field.selectionStart, field.selectionEnd]).toEqual([3, 4])
})

test('the column’s width reaches the heading, so the title starts where the text does', () => {
  heading.setPageWidth(800)
  expect(root.style.getPropertyValue('--heading-reading-width')).toBe('800px')
})

test('the title is out of view only once the heading is drawn and scrolled away', () => {
  const seen: ((entries: { isIntersecting: boolean }[]) => void)[] = []
  vi.stubGlobal(
    'IntersectionObserver',
    class {
      constructor(callback: (entries: { isIntersecting: boolean }[]) => void) {
        seen.push(callback)
      }
      observe() {}
    },
  )
  try {
    const drawn = new ItemHeading(root, () => {})
    const tell = seen[0]
    expect(tell).toBeDefined()
    // The page is loading: the heading is hidden, which is not the title scrolled away.
    tell?.([{ isIntersecting: false }])
    expect(posted).toEqual([])
    drawn.set(plain)
    tell?.([{ isIntersecting: true }])
    tell?.([{ isIntersecting: false }])
    tell?.([{ isIntersecting: false }])
    tell?.([{ isIntersecting: true }])
    expect(posted).toEqual([
      { type: 'titleVisibility', visible: true },
      { type: 'titleVisibility', visible: false },
      { type: 'titleVisibility', visible: true },
    ])
  } finally {
    vi.unstubAllGlobals()
  }
})

test('the app is told when the title’s field takes the keyboard and when it gives it up', () => {
  field.dispatchEvent(new Event('focus'))
  field.dispatchEvent(new Event('blur'))
  expect(posted).toEqual([
    { type: 'titleFocus', focused: true },
    { type: 'titleFocus', focused: false },
  ])
})
