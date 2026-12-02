// A picture of the EcoWattSense Windows client window, drawn in HTML and CSS for the landing hero.
// Its labels, colours and sizes follow client/windows/EcoWattSense.Client.Gui/MainWindow.xaml.
// The values are example data. The picture is decorative: it is one image for screen readers
// (role img with a label) and its inner texts are hidden from them. Used by LandingHero.jsx.
import { Minus, Square, X } from 'lucide-react'

const PREVIEW_LABEL = 'EcoWattSense Windows client, example data'

// Example values of the live cards, written the way the client writes them (MainWindow.xaml.cs
// lines 235 to 241). The CPU bar is the same percent as the CPU text.
const CPU_PERCENT = 8
const EXAMPLE_VALUES = {
  activity: 'Active',
  cpu: `${CPU_PERCENT.toFixed(1)}%`,
  inactivity: '12 seconds',
  power: 'Mains',
  screen: 'Screen lock: unlocked',
}

/**
 * The title bar of the window: its name on the left, the three window buttons on the right.
 * @returns {JSX.Element} The bar.
 */
function TitleBar() {
  return (
    <div className="client-titlebar">
      <span>EcoWattSense</span>
      <span className="client-titlebar-buttons">
        <Minus size={14} strokeWidth={1.5} />
        <Square size={11} strokeWidth={1.5} />
        <X size={15} strokeWidth={1.5} />
      </span>
    </div>
  )
}

/**
 * The dark left column: name, tagline, the navigation items and the slogan at the bottom.
 * Only "This computer" is shown, as in the live mode of the client (MainWindow.xaml: the Settings
 * and Developer items are collapsed).
 * @returns {JSX.Element} The sidebar.
 */
function Sidebar() {
  return (
    <div className="client-sidebar">
      <div className="client-brand">
        <div className="client-brand-name">EcoWattSense</div>
        <div className="client-brand-tagline">Computer Energy Monitor</div>
      </div>
      <div className="client-nav">
        <div className="client-nav-item client-nav-selected">This computer</div>
      </div>
      <div className="client-slogan">
        <div className="client-slogan-top">Save Energy,</div>
        <div className="client-slogan-bottom">A Greener Tomorrow</div>
      </div>
    </div>
  )
}

/**
 * One card of the live panel: a grey label, a big value and a line under it.
 * @param {object} props - Props of the component.
 * @param {string} props.tone - Card colour variant: "green", "white" or "amber".
 * @param {string} props.label - The grey label on top.
 * @param {string} props.value - The big value.
 * @param {import('react').ReactNode} props.children - What stands under the value.
 * @returns {JSX.Element} The card.
 */
function ValueCard({ tone, label, value, children }) {
  return (
    <div className={`client-card client-card-${tone}`}>
      <div className="client-label">{label}</div>
      <div className="client-value">{value}</div>
      {children}
    </div>
  )
}

/**
 * The CPU bar of the CPU card: a grey track with a green fill.
 * @returns {JSX.Element} The bar.
 */
function CpuBar() {
  return (
    <div className="client-cpu-track">
      <div className="client-cpu-fill" style={{ width: `${CPU_PERCENT}%` }} />
    </div>
  )
}

/**
 * The "Reports" card under the four cards.
 * @returns {JSX.Element} The card.
 */
function ReportsCard() {
  return (
    <div className="client-card client-card-white client-reports">
      <div className="client-reports-title">Reports</div>
      <div className="client-reports-line">Last saved: not yet connected</div>
      <div className="client-reports-line">Last accepted by server: not yet connected</div>
      <div className="client-reports-note">Monitoring is running. Report status fields are not yet connected.</div>
    </div>
  )
}

/**
 * The white content area: page title, subtitle, the four cards and the reports card.
 * @returns {JSX.Element} The content area.
 */
function Content() {
  return (
    <div className="client-content">
      <span className="client-badge">Example data</span>
      <div className="client-page-title">This computer</div>
      <div className="client-page-subtitle">Your computer's activity and monitoring status.</div>
      <div className="client-grid">
        <ValueCard tone="green" label="User activity" value={EXAMPLE_VALUES.activity}>
          <div className="client-hint">Based on mouse and keyboard inactivity</div>
        </ValueCard>
        <ValueCard tone="white" label="CPU usage" value={EXAMPLE_VALUES.cpu}>
          <CpuBar />
        </ValueCard>
        <ValueCard tone="amber" label="Time since last input" value={EXAMPLE_VALUES.inactivity}>
          <div className="client-hint client-hint-amber">No input does not always mean wasted energy.</div>
        </ValueCard>
        <ValueCard tone="white" label="Power source" value={EXAMPLE_VALUES.power}>
          <div className="client-screen">{EXAMPLE_VALUES.screen}</div>
        </ValueCard>
      </div>
      <ReportsCard />
      <div className="client-updated">Last reading: 14:32:08</div>
    </div>
  )
}

/**
 * The Windows client window as a picture.
 * @returns {JSX.Element} The window, one image for assistive tools.
 */
export default function ClientWindowPreview() {
  return (
    <div className="client-window" role="img" aria-label={PREVIEW_LABEL}>
      <div aria-hidden="true">
        <TitleBar />
        <div className="client-body">
          <Sidebar />
          <Content />
        </div>
      </div>
    </div>
  )
}
