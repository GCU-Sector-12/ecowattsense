// Public landing page shown at the site root "/" (EWS-15). It replaces the static page
// public/legacy-demo/index.html with the same texts and sections, drawn by React with lucide icons.
// App.jsx shows it for everyone, without the sidebar and without the sign-in guard.
// Its styles are in LandingPage.css; every selector there starts with .ews-landing.
import { useEffect } from 'react'
import LandingHeader from '../components/landing/LandingHeader.jsx'
import LandingHero from '../components/landing/LandingHero.jsx'
import LandingFeatures from '../components/landing/LandingFeatures.jsx'
import LandingProcess from '../components/landing/LandingProcess.jsx'
import { LandingAbout, LandingCta } from '../components/landing/LandingAbout.jsx'
import LandingFooter from '../components/landing/LandingFooter.jsx'
import './LandingPage.css'

const LANDING_TITLE = 'EcoWattSense | Computer Energy Monitoring'

/**
 * Sets the browser tab title while the landing page is shown, and puts the old title back
 * when the page is left.
 * @returns {void}
 */
function useLandingTitle() {
  useEffect(() => {
    const previous = document.title
    document.title = LANDING_TITLE
    return () => {
      document.title = previous
    }
  }, [])
}

/**
 * Makes the jump to an in-page anchor (#features) scroll smoothly while the landing page is
 * shown, as the old static page did. The old value is restored when the page is left.
 * @returns {void}
 */
function useSmoothAnchors() {
  useEffect(() => {
    const root = document.documentElement
    const previous = root.style.scrollBehavior
    root.style.scrollBehavior = 'smooth'
    return () => {
      root.style.scrollBehavior = previous
    }
  }, [])
}

/**
 * The whole landing page.
 * @returns {JSX.Element} The page.
 */
export default function LandingPage() {
  useLandingTitle()
  useSmoothAnchors()

  return (
    <div className="ews-landing">
      <LandingHeader />
      <main>
        <LandingHero />
        <LandingFeatures />
        <LandingProcess />
        <LandingAbout />
        <LandingCta />
      </main>
      <LandingFooter />
    </div>
  )
}
