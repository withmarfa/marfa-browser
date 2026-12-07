import { expect, test, vi } from 'vitest'
import type { LinkRef } from '../src/bridge'
import { ItemLinkStatus } from '../src/links'

const link = (target: string, raw = `[[${target}]]`): LinkRef => ({ raw, target })

test('an unknown link is drawn live, asked once with the others of its pass, and drawn again when it names no item', async () => {
  const asked: LinkRef[][] = []
  const redrawn: string[][] = []
  const status = new ItemLinkStatus(
    async (_item, links) => {
      asked.push(links)
      return links.map((entry) => entry.target === 'Gone')
    },
    (targets) => redrawn.push(targets),
  )
  expect(status.status(link('Plan'), 'note')).toBeUndefined()
  expect(status.status(link('Gone'), 'note')).toBeUndefined()
  expect(status.status(link('Plan'), 'note')).toBeUndefined()
  await vi.waitFor(() => expect(redrawn).toEqual([['Gone']]))
  expect(asked).toEqual([[link('Plan'), link('Gone')]])
  expect(status.status(link('Gone'), 'note')).toEqual({ missing: true })
  expect(status.status(link('Plan'), 'note')).toBeUndefined()
})

test('a link with no target is the page’s own and is never asked', () => {
  const ask = vi.fn(async () => [])
  const status = new ItemLinkStatus(ask, () => {})
  expect(status.status({ raw: '[[#Goals]]', target: '', heading: 'Goals' }, 'note')).toBeUndefined()
  expect(ask).not.toHaveBeenCalled()
})

test('links are told apart by their spelling, so a table cell’s escaped pipe is its own link', async () => {
  const asked: LinkRef[][] = []
  const status = new ItemLinkStatus(
    async (_item, links) => {
      asked.push(links)
      return links.map(() => false)
    },
    () => {},
  )
  const plain = link('Plan', '[[Plan|Label]]')
  const cell = link('Plan', '[[Plan\\|Label]]')
  status.status(plain, 'note')
  status.status(cell, 'note')
  await vi.waitFor(() => expect(asked).toHaveLength(1))
  expect(asked[0]).toEqual([plain, cell])
})

test('an answer for the item the page has left is dropped, and so is one that cannot be read', async () => {
  const redrawn: string[][] = []
  let answer: (value: boolean[] | null) => void = () => {}
  const status = new ItemLinkStatus(
    () => new Promise((resolve) => (answer = resolve)),
    (targets) => redrawn.push(targets),
  )
  status.status(link('Plan'), 'first')
  await Promise.resolve()
  expect(status.status(link('Plan'), 'second')).toBeUndefined()
  answer([true])
  await Promise.resolve()
  expect(redrawn).toEqual([])
  expect(status.status(link('Plan'), 'second')).toBeUndefined()
})

test('the answers are asked for again when the app’s items change, and the old ones stay until the new arrive', async () => {
  let missing = true
  const redrawn: string[][] = []
  const status = new ItemLinkStatus(
    async (_item, links) => links.map(() => missing),
    (targets) => redrawn.push(targets),
  )
  status.status(link('Plan'), 'note')
  await vi.waitFor(() => expect(redrawn).toHaveLength(1))
  missing = false
  status.refresh()
  expect(status.status(link('Plan'), 'note')).toEqual({ missing: true })
  await vi.waitFor(() => expect(redrawn).toHaveLength(2))
  expect(status.status(link('Plan'), 'note')).toBeUndefined()
})
