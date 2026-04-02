// If you want to use Phoenix channels, run `mix help phx.gen.channel`
// to get started and then uncomment the line below.
// import "./user_socket.js"

// You can include dependencies in two ways.
//
// The simplest option is to put them in assets/vendor and
// import them using relative paths:
//
//     import "../vendor/some-package.js"
//
// Alternatively, you can `npm install some-package --prefix assets` and import
// them using a path starting with the package name:
//
//     import "some-package"
//
// If you have dependencies that try to import CSS, esbuild will generate a separate `app.css` file.
// To load it, simply add a second `<link>` to your `root.html.heex` file.

// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import "phoenix_html"
// Establish Phoenix Socket and LiveView configuration.
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import {hooks as colocatedHooks} from "phoenix-colocated/rpd_reader"
import topbar from "../vendor/topbar"

// ─── Reader preferences ───────────────────────────────────────────────────────
// Persists and applies reading preferences (theme, font, font-size, line-height)
// using localStorage. Runs at the module level — no hook needed.
//
// Settings buttons dispatch "reader:update-pref" CustomEvents with { key, value }.
// Special values: fontSize="inc" / "dec" increment/decrement by 1px.

function applyReaderPrefs() {
  const html = document.documentElement
  const size = localStorage.getItem("reader:fontSize") || "18"
  html.setAttribute("data-theme", localStorage.getItem("reader:theme") || "light")
  html.setAttribute("data-font",  localStorage.getItem("reader:font")  || "literata")
  html.style.setProperty("--reader-font-size",  size + "px")
  html.style.setProperty("--reader-line-height", localStorage.getItem("reader:lineHeight") || "1.8")

  // Keep the font size display in sync (present only on chapter page)
  const display = document.getElementById("reader-font-size-display")
  if (display) display.textContent = size + "px"
}

// Apply immediately and re-apply after each LiveView navigation
applyReaderPrefs()
window.addEventListener("phx:page-loading-stop", applyReaderPrefs)

// Close open <details> dropdowns when clicking outside
document.addEventListener("click", (e) => {
  document.querySelectorAll("details[open]").forEach((d) => {
    if (!d.contains(e.target)) d.removeAttribute("open")
  })
})

// Handle preference changes dispatched from settings buttons
window.addEventListener("reader:update-pref", (e) => {
  const { key, value } = e.detail
  if (key === "fontSize" && value === "inc") {
    const current = parseInt(localStorage.getItem("reader:fontSize") || "18", 10)
    localStorage.setItem("reader:fontSize", String(current + 1))
  } else if (key === "fontSize" && value === "dec") {
    const current = parseInt(localStorage.getItem("reader:fontSize") || "18", 10)
    localStorage.setItem("reader:fontSize", String(Math.max(10, current - 1)))
  } else {
    localStorage.setItem(`reader:${key}`, value)
  }
  applyReaderPrefs()
})

const Hooks = {}

// PasskeyRegistration: handles WebAuthn passkey registration challenge from server
Hooks.PasskeyRegistration = {
  mounted() {
    this.handleEvent("passkey_challenge", async (options) => {
      try {
        const publicKey = {
          challenge: Uint8Array.from(atob(options.challenge), c => c.charCodeAt(0)),
          rp: options.rp,
          user: {
            ...options.user,
            id: Uint8Array.from(atob(options.user.id), c => c.charCodeAt(0)),
          },
          pubKeyCredParams: options.pubKeyCredParams,
          timeout: options.timeout,
          attestation: options.attestation,
        }

        const credential = await navigator.credentials.create({ publicKey })
        const response = credential.response

        const label = prompt('Name this passkey (e.g. "MacBook Touch ID"):', 'Passkey') || 'Passkey'

        this.pushEvent("passkey_register_complete", {
          attestation_object: btoa(String.fromCharCode(...new Uint8Array(response.attestationObject))),
          client_data_json: btoa(String.fromCharCode(...new Uint8Array(response.clientDataJSON))),
          label: label,
        })
      } catch (err) {
        console.error("Passkey registration failed:", err)
        this.pushEvent("passkey_register_error", {reason: err.message || err.toString()})
      }
    })
  }
}

// PasskeyAuth: handles WebAuthn passkey authentication challenge from server
Hooks.PasskeyAuth = {
  mounted() {
    this.handleEvent("passkey_auth_challenge", async (options) => {
      try {
        const publicKey = {
          challenge: Uint8Array.from(atob(options.challenge), c => c.charCodeAt(0)),
          rpId: options.rp_id,
          timeout: options.timeout,
          userVerification: "preferred"
        }
        const credential = await navigator.credentials.get({ publicKey })
        const { response } = credential
        this.pushEvent("passkey_auth_complete", {
          credential_id: btoa(String.fromCharCode(...new Uint8Array(credential.rawId))),
          auth_data: btoa(String.fromCharCode(...new Uint8Array(response.authenticatorData))),
          sig: btoa(String.fromCharCode(...new Uint8Array(response.signature))),
          client_data_json: btoa(String.fromCharCode(...new Uint8Array(response.clientDataJSON)))
        })
      } catch (err) {
        console.error("Passkey login failed:", err)
        this.pushEvent("passkey_auth_error", { reason: err.message || err.toString() })
      }
    })
  }
}

// SeriesScroll: triggers "load_more" when the sentinel div enters the viewport.
// Disconnects after firing to prevent double-loads, then reconnects on updated()
// (which LiveView calls after the server re-renders the sentinel with more items).
// When has_more becomes false the sentinel is removed and destroyed() cleans up.
Hooks.SeriesScroll = {
  mounted() { this.setupObserver() },
  updated() { this.setupObserver() },
  destroyed() {
    if (this.observer) this.observer.disconnect()
  },
  setupObserver() {
    if (this.observer) this.observer.disconnect()
    this.observer = new IntersectionObserver((entries) => {
      if (entries[0].isIntersecting) {
        this.observer.disconnect()
        this.pushEvent("load_more", {})
      }
    }, { rootMargin: "100px" })
    this.observer.observe(this.el)
  }
}

// ChapterProgress: fires "chapter_read" server event when 75% of chapter is scrolled
Hooks.ChapterProgress = {
  mounted() {
    this.chapter = this.el.dataset.chapter
    this.marked = false
    this.handler = () => {
      if (this.marked) return
      const el = this.el
      const scrolled = window.scrollY + window.innerHeight
      const total = el.offsetTop + el.offsetHeight
      if (total > 0 && scrolled / total >= 0.75) {
        this.marked = true
        this.pushEvent("chapter_read", {})
      }
    }
    window.addEventListener("scroll", this.handler, { passive: true })
  },
  updated() {
    const newChapter = this.el.dataset.chapter
    if (newChapter !== this.chapter) {
      this.chapter = newChapter
      this.marked = false
      window.scrollTo(0, 0)
    }
  },
  destroyed() {
    window.removeEventListener("scroll", this.handler)
  }
}

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: {_csrf_token: csrfToken},
  hooks: {...colocatedHooks, ...Hooks},
})

// Show progress bar on live navigation and form submits
topbar.config({barColors: {0: "#29d"}, shadowColor: "rgba(0, 0, 0, .3)"})
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())

// connect if there are any LiveViews on the page
liveSocket.connect()

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket

// The lines below enable quality of life phoenix_live_reload
// development features:
//
//     1. stream server logs to the browser console
//     2. click on elements to jump to their definitions in your code editor
//
if (process.env.NODE_ENV === "development") {
  window.addEventListener("phx:live_reload:attached", ({detail: reloader}) => {
    // Enable server log streaming to client.
    // Disable with reloader.disableServerLogs()
    reloader.enableServerLogs()

    // Open configured PLUG_EDITOR at file:line of the clicked element's HEEx component
    //
    //   * click with "c" key pressed to open at caller location
    //   * click with "d" key pressed to open at function component definition location
    let keyDown
    window.addEventListener("keydown", e => keyDown = e.key)
    window.addEventListener("keyup", _e => keyDown = null)
    window.addEventListener("click", e => {
      if(keyDown === "c"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtCaller(e.target)
      } else if(keyDown === "d"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtDef(e.target)
      }
    }, true)

    window.liveReloader = reloader
  })
}

