.pragma library

// The shelf service, for bar widgets the shell will not hand it to (a
// replacement bar gives widgets a facade whose serviceFor() returns null).
// `.pragma library` makes this one instance per engine, so the service and
// every monitor's bar widget meet here regardless of load order.
var _service = null

function set(service) {
  _service = service
}

function get() {
  return _service
}

// Only the instance that registered may unregister, so a reloaded service
// coming up before the old one is destroyed is not wiped out by it.
function clear(service) {
  if (_service === service) _service = null
}
