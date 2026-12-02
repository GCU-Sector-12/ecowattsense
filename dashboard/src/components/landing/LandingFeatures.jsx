// "Features" section of the landing page (anchor #features): four cards with an icon each.
// Icons are lucide-react. Where the dashboard menu already has an icon for the same idea the
// same icon is used (computers: Monitor, energy: BarChart3, history: FileText).
import { BarChart3, FileText, Monitor, ScanSearch } from 'lucide-react'
import DashboardLink from './DashboardLink.jsx'

const FEATURES = [
  {
    Icon: Monitor,
    title: 'Device Monitoring',
    text: 'See whether monitored computers are active, idle or unused.',
    link: 'View dashboard →',
  },
  {
    Icon: BarChart3,
    title: 'Energy Estimates',
    text: 'See estimated energy, cost and CO2 per day, for all computers and for each computer.',
    link: 'View energy →',
  },
  {
    Icon: FileText,
    title: 'Usage History',
    text: 'Look at the energy and the states of each computer on past days.',
    link: 'View history →',
  },
  {
    Icon: ScanSearch,
    title: 'Find Waste',
    text: 'See which computers are switched on but idle or unused.',
    link: 'Sign in →',
  },
]

/**
 * One feature card.
 * @param {{Icon: import('react').ElementType, title: string, text: string, link: string}} props -
 *   The lucide icon component, the heading, the sentence and the link text.
 * @returns {JSX.Element} The card.
 */
function FeatureCard({ Icon, title, text, link }) {
  return (
    <article className="card">
      <div className="card-icon"><Icon size={24} aria-hidden="true" /></div>
      <h3>{title}</h3>
      <p>{text}</p>
      <DashboardLink className="card-link">{link}</DashboardLink>
    </article>
  )
}

/**
 * The features section.
 * @returns {JSX.Element} The section.
 */
export default function LandingFeatures() {
  return (
    <section className="section section-white" id="features">
      <div className="section-heading centered">
        <span className="section-kicker">FEATURES</span>
        <h2>See what matters at a glance</h2>
        <p>
          EcoWattSense shows the main facts: the state of each computer,
          estimated energy, cost and CO2, and the history of each computer.
        </p>
      </div>

      <div className="cards feature-cards">
        {FEATURES.map((feature) => <FeatureCard key={feature.title} {...feature} />)}
      </div>
    </section>
  )
}
