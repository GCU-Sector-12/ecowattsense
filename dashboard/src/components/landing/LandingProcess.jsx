// "How it works" section of the landing page (anchor #how-it-works): three numbered steps.
// Used by LandingPage.jsx.

const STEPS = [
  {
    number: '01',
    title: 'Monitor',
    text: 'The client checks whether each computer is active, idle or unused.',
  },
  {
    number: '02',
    title: 'Estimate',
    text: 'The server estimates the energy from the state of each computer. A client that can measure energy sends the measured value.',
  },
  {
    number: '03',
    title: 'Understand',
    text: 'The dashboard shows the state of each computer, the energy, cost and CO2, and the history by day.',
  },
]

/**
 * One numbered step.
 * @param {{number: string, title: string, text: string}} props - Step number, heading and sentence.
 * @returns {JSX.Element} The step.
 */
function Step({ number, title, text }) {
  return (
    <article>
      <span className="step-number">{number}</span>
      <h3>{title}</h3>
      <p>{text}</p>
    </article>
  )
}

/**
 * The how it works section.
 * @returns {JSX.Element} The section.
 */
export default function LandingProcess() {
  return (
    <section className="section process-section" id="how-it-works">
      <div className="section-heading">
        <span className="section-kicker">HOW IT WORKS</span>
        <h2>From computer activity to useful insight</h2>
        <p>EcoWattSense turns simple monitoring information into a clear dashboard.</p>
      </div>

      <div className="process-grid">
        {STEPS.map((step) => <Step key={step.number} {...step} />)}
      </div>
    </section>
  )
}
