local command = {
  lua = "lua %s",
  ruby = "ruby %s",
  python = "python3 %s",
  c = "gcc -Wall %s -o %s",
  cpp = "g++ -Wall %s -o %s",
  rust = "rustc %s -o %s",
  pascal = "fpc %s -o%s"
}

return command
