// INTEGRATION TEST: the public landing page at "/" (EWS-15), rendered inside the whole App.
// Proves: "/" shows the landing page for everyone without the app shell, its anchors and sections
// match, it has no emoji and uses lucide icons, every dashboard link goes through the route guard,
// the mobile menu and the page title work, and old "/#computers" links still move to their page.
import { act, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { readFileSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
import App, { PAGES } from '../App.jsx'
import { renderWithMantine } from '../test/render.jsx'
import { createSampleSession, clearSampleSession } from '../auth/sampleSession.js'
import { navigate, redirectOldHash, resolveRoute } from '../usePath.js'

const DASHBOARD = join(dirname(fileURLToPath(import.meta.url)), '..', '..')
const LANDING_TITLE = 'EcoWattSense | Computer Energy Monitoring'
const EMOJI = /\p{Extended_Pictographic}/u

beforeEach(() => clearSampleSession())
afterEach(() => {
  clearSampleSession()
  sessionStorage.clear()
})

/**
 * Reads a text file of the dashboard folder.
 * @param {string} relative - Path inside dashboard/, for example "nginx.conf".
 * @returns {string} The file text.
 */
function readDashboardFile(relative) {
  return readFileSync(join(DASHBOARD, relative), 'utf8')
}

/** @returns {HTMLAnchorElement[]} Every link on the page that is not an in-page anchor. */
function outgoingLinks() {
  const links = [...document.querySelectorAll('a[href]')]
  return links.filter((link) => !link.getAttribute('href').startsWith('#'))
}

it('shows the landing page at "/" without a session and without the app shell', () => {
  renderWithMantine(<App />)
  expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('See how much energy your computers use.')
  expect(window.location.pathname).toBe('/')
  expect(screen.queryByRole('link', { name: 'Computers' })).toBeNull()
  expect(screen.queryByLabelText('Open dashboard navigation')).toBeNull()
  expect(screen.queryByRole('heading', { name: 'Sign in' })).toBeNull()
})

it('shows the landing page at "/" for a signed-in user too', () => {
  createSampleSession('admin')
  renderWithMantine(<App />)
  expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('See how much energy your computers use.')
  expect(screen.queryByRole('link', { name: 'Computers' })).toBeNull()
})

it('resolves the empty path to the landing page and does not accept "/landing"', () => {
  const names = Object.keys(PAGES)
  expect(names).toContain('landing')
  expect(resolveRoute('', names)).toEqual({ page: 'landing', menuKey: null })
  expect(resolveRoute('landing', names)).toEqual({ page: 'not-found', menuKey: null })
})

it('has the sections home, features, how-it-works and about, and every anchor reaches one', () => {
  renderWithMantine(<App />)
  const ids = ['home', 'features', 'how-it-works', 'about']
  ids.forEach((id) => expect(document.getElementById(id)).not.toBeNull())
  const anchors = [...document.querySelectorAll('a[href^="#"]')].map((link) => link.getAttribute('href').slice(1))
  expect(anchors.length).toBeGreaterThanOrEqual(5)
  anchors.forEach((id) => expect(document.getElementById(id)).not.toBeNull())
})

it('keeps every text of the static page', () => {
  renderWithMantine(<App />)
  const text = document.body.textContent
  const expected = [
    'COMPUTER ENERGY MONITORING',
    'Find wasted energy.',
    'See what matters at a glance',
    'Device Monitoring',
    'Energy Estimates',
    'Usage History',
    'Find Waste',
    'From computer activity to useful insight',
    'Energy monitoring for a greener workplace.',
    'Monitor. Estimate. Understand.',
    'See your computers in one place.',
    'Computer Energy Monitoring System',
    '2026 EcoWattSense. Student project of Group 12.',
  ]
  expected.forEach((part) => expect(text).toContain(part))
})

it('has no emoji in its text', () => {
  renderWithMantine(<App />)
  expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent('Find wasted energy.')
  expect(document.body.textContent).not.toMatch(EMOJI)
})

it('draws the logo, the four feature cards and the about visual with lucide icons', () => {
  renderWithMantine(<App />)
  const logo = document.querySelector('header a svg')
  expect(logo).toHaveClass('lucide-leaf')
  const cards = [...document.querySelectorAll('#features article')]
  expect(cards).toHaveLength(4)
  const names = ['lucide-monitor', 'lucide-chart-column', 'lucide-file-text', 'lucide-scan-search']
  cards.forEach((card, index) => expect(card.querySelector('svg')).toHaveClass('lucide', names[index]))
  expect(document.querySelector('#about svg')).toHaveClass('lucide-leaf')
  expect(document.querySelector('footer svg')).toHaveClass('lucide-leaf')
})

it('sends every link that opens the dashboard to /dashboard', () => {
  renderWithMantine(<App />)
  const hrefs = outgoingLinks().map((link) => link.getAttribute('href'))
  expect(hrefs.length).toBeGreaterThanOrEqual(9)
  expect(hrefs.every((href) => href === '/dashboard')).toBe(true)
})

it('a visitor without a session who opens the dashboard goes to /login and returns to /dashboard', async () => {
  renderWithMantine(<App />)
  await userEvent.click(screen.getByRole('link', { name: 'Open Dashboard' }))
  expect(window.location.pathname).toBe('/login')
  expect(sessionStorage.getItem('ews-return-route')).toBe('/dashboard')
})

it('a signed-in user who opens the dashboard goes straight to it', async () => {
  createSampleSession('admin')
  renderWithMantine(<App />)
  await userEvent.click(screen.getByRole('link', { name: 'Open Dashboard' }))
  expect(window.location.pathname).toBe('/dashboard')
  expect(await screen.findByRole('heading', { name: 'Welcome to EcoWattSense!' })).toBeInTheDocument()
})

it('the menu button opens and closes the navigation, and a nav link closes it', async () => {
  renderWithMantine(<App />)
  const button = screen.getByRole('button', { name: 'Open menu' })
  const nav = document.querySelector('header nav')
  expect(button).toHaveAttribute('aria-expanded', 'false')
  expect(nav).not.toHaveClass('mobile-open')
  await userEvent.click(button)
  expect(button).toHaveAttribute('aria-expanded', 'true')
  expect(nav).toHaveClass('mobile-open')
  await userEvent.click(screen.getByRole('link', { name: 'Features' }))
  expect(nav).not.toHaveClass('mobile-open')
})

it('sets the page title on the landing page and restores it when leaving', () => {
  document.title = 'EcoWattSense'
  createSampleSession('admin')
  renderWithMantine(<App />)
  expect(document.title).toBe(LANDING_TITLE)
  act(() => navigate('/settings'))
  expect(document.title).toBe('EcoWattSense')
})

it('moves an old "/#computers" address to /computers but leaves the landing anchors alone', () => {
  window.history.replaceState(null, '', '/#computers')
  redirectOldHash()
  expect(window.location.pathname).toBe('/computers')
  window.history.replaceState(null, '', '/#features')
  redirectOldHash()
  expect(window.location.pathname).toBe('/')
  expect(window.location.hash).toBe('#features')
})

it('nginx has no "location = /" block, so "/" uses the single page app fallback', () => {
  const conf = readDashboardFile('nginx.conf')
  expect(conf).not.toMatch(/location = \/ \{/)
  expect(conf).toMatch(/location \/ \{[^}]*try_files \$uri \/index\.html;/)
  expect(conf).toMatch(/location \/legacy-demo\/ \{/)
})

/**
 * Lists the selectors of the landing style sheet, one string per selector.
 * @returns {string[]} Selectors without comments and without at-rule heads.
 */
function landingSelectors() {
  const css = readDashboardFile('src/pages/LandingPage.css').replace(/\/\*[\s\S]*?\*\//g, '')
  const heads = [...css.matchAll(/([^{}]+)\{/g)].map((match) => match[1].trim())
  const rules = heads.filter((head) => !head.startsWith('@'))
  return rules.flatMap((head) => head.split(',').map((selector) => selector.trim()))
}

it('every selector of the landing style sheet starts with the root class .ews-landing', () => {
  const selectors = landingSelectors()
  expect(selectors.length).toBeGreaterThan(40)
  const loose = selectors.filter((selector) => !selector.startsWith('.ews-landing'))
  expect(loose).toEqual([])
})

it('the hero image stays the shared file under /legacy-demo/', () => {
  const css = readDashboardFile('src/pages/LandingPage.css')
  expect(css).toContain("url('/legacy-demo/EcoWattSenseBg1.png')")
})

/**
 * Returns the declarations of the first rule with this exact selector in the landing style sheet.
 * @param {string} selector - Selector as written in the file, for example ".ews-landing .navbar".
 * @returns {string} The text between the braces, or an empty string when the rule is missing.
 */
function ruleBody(selector) {
  const css = readDashboardFile('src/pages/LandingPage.css').replace(/\/\*[\s\S]*?\*\//g, '')
  const escaped = selector.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
  const match = css.match(new RegExp(`(?:^|[}\\s])${escaped}\\s*\\{([^}]*)\\}`))
  return match ? match[1] : ''
}

it('the menu bar stays at the top while the page scrolls, above the sections', () => {
  const body = ruleBody('.ews-landing .navbar')
  expect(body).toMatch(/position:\s*(sticky|fixed)/)
  expect(body).toMatch(/top:\s*0\b/)
  expect(body).toMatch(/z-index:\s*\d+/)
})

it('the menu bar is not made static or relative again in the phone layout', () => {
  const css = readDashboardFile('src/pages/LandingPage.css')
  expect(css).not.toMatch(/\.navbar\s*\{[^}]*position:\s*(relative|static)/)
})

it('the menu bar has the colour of the dashboard sidebar', () => {
  expect(ruleBody('.ews-landing .navbar')).toMatch(/background:\s*var\(--ews-green-900/)
})

it('the menu bar links and the brand use the light text colour of the sidebar', () => {
  expect(ruleBody('.ews-landing .navbar')).toContain('var(--ews-text-on-dark')
  expect(ruleBody('.ews-landing .navbar nav a:not(.btn):hover')).toContain('var(--ews-green-700')
})

it('the sections keep a scroll offset so a bar anchor does not hide their start', () => {
  expect(ruleBody('.ews-landing section[id]')).toMatch(/scroll-margin-top:\s*\d+px/)
})
