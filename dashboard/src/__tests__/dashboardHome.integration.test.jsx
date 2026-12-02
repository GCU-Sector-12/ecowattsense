// INTEGRATION TEST: the dashboard home is always the path /dashboard, never "/" (EWS-15).
// Proves: the menu item Dashboard links to /dashboard, and no link in the app points to the start address "/".
import { screen } from '@testing-library/react'
import App from '../App.jsx'
import { renderWithMantine } from '../test/render.jsx'
import { createSampleSession, clearSampleSession } from '../auth/sampleSession.js'

// The start address "/" is the landing page, so these checks open the Dashboard at /dashboard first.
beforeEach(() => {
  createSampleSession('admin')
  window.history.replaceState(null, '', '/dashboard')
})
afterEach(() => clearSampleSession())

it('the Dashboard menu item links to /dashboard', () => {
  renderWithMantine(<App />)
  expect(screen.getByRole('link', { name: 'Dashboard' })).toHaveAttribute('href', '/dashboard')
})

it('no link in the app points to the start address "/"', () => {
  const view = renderWithMantine(<App />)
  const hrefs = [...view.container.ownerDocument.querySelectorAll('a[href]')].map((a) => a.getAttribute('href'))
  expect(hrefs).not.toContain('/')
})
