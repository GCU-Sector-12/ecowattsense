// Tests of StateBadge: the word for each state, the Unknown fallback and the amber rule.
import { expect, it } from 'vitest'
import { screen } from '@testing-library/react'
import StateBadge from '../StateBadge.jsx'
import { renderWithMantine } from '../test/render.jsx'

/**
 * Checks that a state is shown with its word, so colour is never the only sign.
 * @param {string} state - State name given to the badge.
 * @param {string} word - Text expected in the DOM.
 * @returns {void} Throws when the word is missing.
 */
function showsWord(state, word) {
  renderWithMantine(<StateBadge state={state} />)
  expect(screen.getByText(word)).toBeInTheDocument()
}

it.each([
  ['active', 'Active'],
  ['idle', 'Idle'],
  ['unused', 'Unused'],
  ['no_data', 'No data'],
  ['sleeping', 'Unknown'],
  [undefined, 'Unknown'],
  ['toString', 'Unknown'],
])('shows the word for state %s', showsWord)

/**
 * Checks the grey dot of an unrecognised state.
 * @returns {void} Throws when the dot has another colour.
 */
function unknownIsGrey() {
  const { container } = renderWithMantine(<StateBadge state="sleeping" />)
  expect(container.querySelector('[aria-hidden="true"]').style.background).toBe('var(--ews-text-muted)')
}

it('draws a grey dot for an unknown state', unknownIsGrey)

/**
 * Checks that the Idle word uses the text colour while the dot stays amber.
 * @returns {void} Throws when either colour differs.
 */
function idleWordIsNotAmber() {
  const { container } = renderWithMantine(<StateBadge state="idle" />)
  expect(container.querySelector('.mantine-Badge-root').style.color).toBe('var(--ews-text)')
  expect(container.querySelector('[aria-hidden="true"]').style.background).toBe('var(--ews-idle)')
}

it('never writes the Idle word in amber', idleWordIsNotAmber)
