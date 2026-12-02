// "About" section of the landing page (anchor #about) and the closing call to action under it.
// Used by LandingPage.jsx. The leaf is the same lucide icon as the logo.
import { Leaf } from 'lucide-react'
import DashboardLink from './DashboardLink.jsx'

/**
 * The about section with its picture card.
 * @returns {JSX.Element} The section.
 */
export function LandingAbout() {
  return (
    <section className="section about landing-about" id="about">
      <div className="about-copy">
        <span className="section-kicker">ABOUT ECOWATTSENSE</span>
        <h2>Energy monitoring for a greener workplace.</h2>
        <p>
          Computers are often left powered on even when they are no longer being
          actively used. EcoWattSense helps make that usage visible.
        </p>
        <p>
          The dashboard is simple to use. It is made for organisations with many
          computers, for example offices and labs.
        </p>
        <DashboardLink className="btn">Launch EcoWattSense</DashboardLink>
      </div>

      <div className="about-visual">
        <div className="eco-orb"><Leaf size={46} className="leaf-icon" aria-hidden="true" /></div>
        <h3>Monitor. Estimate. Understand.</h3>
        <p>Clearer information can support better energy decisions.</p>
      </div>
    </section>
  )
}

/**
 * The closing call to action.
 * @returns {JSX.Element} The section.
 */
export function LandingCta() {
  return (
    <section className="landing-cta">
      <div>
        <span className="section-kicker light-kicker">HAVE AN ACCOUNT?</span>
        <h2>See your computers in one place.</h2>
        <p>Sign in to open the EcoWattSense dashboard and see all pages.</p>
      </div>
      <DashboardLink className="btn cta-light">Sign in</DashboardLink>
    </section>
  )
}
