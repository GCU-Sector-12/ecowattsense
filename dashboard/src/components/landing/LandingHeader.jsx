// Header of the landing page: logo, the menu button for phones and the navigation links.
// Used by LandingPage.jsx. The menu state lives here, no global script is needed.
import { useState } from 'react'
import { Leaf, Menu, X } from 'lucide-react'
import DashboardLink from './DashboardLink.jsx'

const SECTION_LINKS = [
  { href: '#home', label: 'Home' },
  { href: '#features', label: 'Features' },
  { href: '#how-it-works', label: 'How It Works' },
  { href: '#about', label: 'About' },
]

/**
 * Top bar of the landing page. On a phone the links hide behind the menu button.
 * @returns {JSX.Element} The header.
 */
export default function LandingHeader() {
  const [open, setOpen] = useState(false)
  const MenuIcon = open ? X : Menu

  /**
   * Flips the phone menu.
   * @returns {void}
   */
  function toggleMenu() {
    setOpen((current) => !current)
  }

  /**
   * Closes the phone menu after a link in it was used.
   * @returns {void}
   */
  function closeMenu() {
    setOpen(false)
  }

  return (
    <header className="navbar">
      <a href="#home" className="logo logo-link">
        <Leaf size={28} className="leaf-icon" aria-hidden="true" />
        EcoWattSense
      </a>

      <button
        type="button"
        className="mobile-menu-btn"
        aria-label="Open menu"
        aria-expanded={open}
        aria-controls="mainNav"
        onClick={toggleMenu}
      >
        <MenuIcon size={24} aria-hidden="true" />
      </button>

      <nav id="mainNav" className={open ? 'mobile-open' : undefined}>
        {SECTION_LINKS.map((link) => (
          <a key={link.href} href={link.href} onClick={closeMenu}>{link.label}</a>
        ))}
        <DashboardLink className="login-link" onClick={closeMenu}>Login</DashboardLink>
        <DashboardLink className="btn" onClick={closeMenu}>Sign in</DashboardLink>
      </nav>
    </header>
  )
}
