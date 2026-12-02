// INTEGRATION TEST: the login page has a "Back to home" link to the public landing page (EWS-15).
// Proves: the link has href "/", shows the ArrowLeft icon, opens the landing page without a reload,
// and is also shown when the route guard puts the login page on another address.
import { screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import App from '../App.jsx'
import { clearSampleSession } from '../auth/sampleSession.js'
import { renderWithMantine } from '../test/render.jsx'

beforeEach(() => {
  clearSampleSession()
  sessionStorage.clear()
})
afterEach(() => {
  clearSampleSession()
  sessionStorage.clear()
})

/**
 * Opens the app at an address and waits for the login page.
 * @param {string} path - The address to open, for example "/login".
 * @returns {Promise<HTMLElement>} The "Back to home" link.
 */
async function openLogin(path) {
  window.history.replaceState(null, '', path)
  renderWithMantine(<App />)
  await screen.findByRole('heading', { name: 'Welcome back' })
  return screen.getByRole('link', { name: 'Back to home' })
}

it('shows a Back to home link to "/" on the login page', async () => {
  const link = await openLogin('/login')
  expect(link).toHaveAttribute('href', '/')
})

it('draws the ArrowLeft icon inside the link', async () => {
  const link = await openLogin('/login')
  expect(link.querySelector('svg.lucide-arrow-left')).not.toBeNull()
})

it('opens the landing page and leaves the login page when the link is clicked', async () => {
  const user = userEvent.setup()
  const link = await openLogin('/login')
  await user.click(link)
  expect(window.location.pathname).toBe('/')
  expect(screen.queryByRole('heading', { name: 'Welcome back' })).toBeNull()
  expect(screen.queryByRole('link', { name: 'Back to home' })).toBeNull()
  // The landing page itself must be on screen, not a blank or not-found render.
  expect(document.querySelector('.ews-landing')).not.toBeNull()
  expect(document.title).toBe('EcoWattSense | Computer Energy Monitoring')
})

it('shows the link when the guard shows the login page for a protected address', async () => {
  const link = await openLogin('/computers')
  expect(window.location.pathname).toBe('/login')
  expect(link).toHaveAttribute('href', '/')
})
