fn main {
  let args = @env.args()
  let rest : Array[String] = []
  let mut idx = 0
  // Skip the native executable path (args[0]) and JS runner/script paths.
  while idx < args.length() &&
    (idx == 0 || args[idx].has_suffix(".js") || args[idx].has_suffix(".mjs")) {
    idx += 1
  }
  while idx < args.length() {
    rest.push(args[idx])
    idx += 1
  }
  let code = @cli.run_cli(rest)
  @env.exit(code)
}
