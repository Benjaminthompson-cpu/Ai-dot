# Duo Screen Controller
Personal, experimental screen-controller build, derived from the open-source SkyPhone project by Anand Agarawala and Juan Quenga, Apache-2.0. Pinned upstream revision 42217f274467e1bb375b81fd816a3a921d20c469.
 
The native system observes real iPhone screen images, streams them and voice via the existing ChatGPT Skydive service, and routes returned visual actions through authenticated Apple developer services using a local packet tunnel. It is not a shortcut-only assistant. No separate paid API mode. Live service only where an existing ChatGPT entitlement permits it. Not affiliated with Apple or OpenAI.
 
iOS 27+, Developer Mode, explicit trusted device pairing, signed host plus embedded packet-tunnel extension with approved provisioning, and supported developer image are mandatory. FlekDeck signing support must be checked; unsigned IPA is not a working signed app by itself. No new paid subscription, certificate, service or larger runner. If the existing signing identity does not support the entitlement or Skydive is not included, stop rather than buy anything.
 
Duo wake phrase: train Apple's Vocal Shortcuts "Duo" for the Start Duo App Shortcut (or Siri Request "Start Duo"). Requires local authentication, system permissions and sharing acknowledgement. Does not implement an always-listening third-party wake word. When a session is active you can speak naturally; use Pause or Stop to shut off microphone and screen capture. High temperature stops the live session. Standard low reasoning, fresh-frame checks and direct app launch reduce latency without extra quota. Actual speed depends on the device and network; no instant guarantee.
 
On-device screen and tap test is the first required validation; test Calculator on the paired phone before navigating other apps. Never give the model credentials, payments or destructive actions. Such actions must be performed by the device owner. Never pair an unauthorized device.
 
Build with standard free public GitHub Xcode 27 runner. Source overlay disables the optional metered developer API and upstream feedback/analytics configuration. It preserves all required Apple provisioning and local pairing safeguards, upstream license and third-party notices.
