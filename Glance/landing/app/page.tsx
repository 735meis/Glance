const tasks = [
  {
    number: "01",
    title: "Read a page",
    detail: "Books, letters, and printed documents.",
  },
  {
    number: "02",
    title: "Read a menu or sign",
    detail: "The useful words, without the visual clutter.",
  },
  {
    number: "03",
    title: "Identify currency",
    detail: "Tell a one-dollar bill from a twenty.",
  },
  {
    number: "04",
    title: "Find expiration dates",
    detail: "A short answer from a crowded package.",
  },
  {
    number: "05",
    title: "Read a prescription label",
    detail: "Medication name and dosage, clearly.",
  },
  {
    number: "06",
    title: "Identify an object or color",
    detail: "Like finding the black jacket.",
  },
];

export default function Home() {
  return (
    <main>
      <nav className="nav" aria-label="Primary navigation">
        <a className="wordmark" href="#top" aria-label="Glance home">
          <span className="focus-dot" aria-hidden="true" />
          Glance
        </a>
        <a className="nav-link" href="#demo">
          See the demo
        </a>
      </nav>

      <section className="hero" id="top" aria-labelledby="hero-title">
        <div className="eyebrow">
          <span aria-hidden="true">●</span> Private. On device. One frame at a time.
        </div>

        <div className="hero-grid">
          <div className="hero-copy">
            <h1 id="hero-title">
              Ask what matters.
              <br />
              <em>Hear one clear answer.</em>
            </h1>
            <p className="lede">
              Glance is a native iPhone visual assistant for blind and low-vision
              people. Point the camera, ask a precise question, and get a short
              spoken answer.
            </p>
            <a className="primary-link" href="#how-it-helps">
              Explore what Glance can do
              <span aria-hidden="true">↓</span>
            </a>

            <div className="offline-callout">
              <span className="offline-mark" aria-hidden="true">
                ✓
              </span>
              <div>
                <strong>Gemma 3n runs fully on your iPhone.</strong>
                <p>
                  Every answer is processed on device. No inference-time
                  internet, cloud upload, or remote storage.
                </p>
              </div>
            </div>
          </div>

          <div className="viewfinder" aria-hidden="true">
            <span className="corner corner-tl" />
            <span className="corner corner-tr" />
            <span className="corner corner-bl" />
            <span className="corner corner-br" />
            <span className="target">
              <span />
            </span>
            <p>One question. One frame.</p>
          </div>
        </div>
      </section>

      <section className="principle" aria-labelledby="principle-title">
        <p className="section-label">A deliberate kind of assistant</p>
        <div>
          <h2 id="principle-title">Not a describe-everything camera.</h2>
          <p>
            Glance never watches passively. Every action begins with you: one
            tap or spoken question, one captured frame, one focused response.
            The on-device Gemma 3n model understands the frame locally—nothing
            is sent to a server in the demo path.
          </p>
        </div>
      </section>

      <section className="tasks" id="how-it-helps" aria-labelledby="tasks-title">
        <div className="section-heading">
          <p className="section-label">The hackathon MVP</p>
          <h2 id="tasks-title">Six everyday questions, answered simply.</h2>
        </div>

        <ol className="task-grid">
          {tasks.map((task) => (
            <li key={task.number}>
              <span className="task-number" aria-hidden="true">
                {task.number}
              </span>
              <h3>{task.title}</h3>
              <p>{task.detail}</p>
            </li>
          ))}
        </ol>
      </section>

      <section className="demo" id="demo" aria-labelledby="demo-title">
        <div className="demo-copy">
          <p className="section-label">See it in action</p>
          <h2 id="demo-title">A question becomes an answer in moments.</h2>
          <p>
            The final walkthrough will live here after the team records the
            native iOS demo.
          </p>
        </div>

        <div className="demo-frame" role="img" aria-label="Glance demo preview showing the question what bill is this and the answer that is a twenty-dollar bill">
          <div className="demo-topline">
            <span>Native iOS demo</span>
            <span className="live-pill">Preview</span>
          </div>
          <div className="demo-conversation">
            <p className="question">“What bill is this?”</p>
            <div className="answer">
              <span className="answer-mark" aria-hidden="true">✓</span>
              <p>That is a $20 bill.</p>
            </div>
          </div>
          <p className="demo-note">Demo video placeholder</p>
        </div>
      </section>

      <footer>
        <a className="wordmark" href="#top">
          <span className="focus-dot" aria-hidden="true" />
          Glance
        </a>
        <p>Built for clear answers, dignity, and independence.</p>
        <p className="hackathon">Hackathon project · 2026</p>
      </footer>
    </main>
  );
}
