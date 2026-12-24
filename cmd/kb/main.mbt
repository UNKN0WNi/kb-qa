fn is_command_name(arg : String) -> Bool {
  arg == "ingest" ||
  arg == "ask" ||
  arg == "eval" ||
  arg == "replay" ||
  arg == "verify-cassette"
}

fn find_command(args : Array[String], index : Int) -> String {
  if index >= args.length() {
    "--help"
  } else if is_command_name(args[index]) {
    args[index]
  } else {
    find_command(args, index + 1)
  }
}

fn main {
  let args = @env.args()
  let command = find_command(args, 0)
  println(@cli.run_command(command))
  println("")
  println("module boundaries:")
  println(@cli.architecture_modules())
}
