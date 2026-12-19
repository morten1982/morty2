local ansi = {
-- extrem langer string: 12345678901234567890123456789012345678901234567890 if then else if then else if then    Hello World

    reset = "\27[0m",
    style = {
        bold          = "\27[1m",
        dim           = "\27[2m",
        italic        = "\27[3m",
        underline     = "\27[4m",
        blink         = "\27[5m",
        reverse       = "\27[7m",
        strikethrough = "\27[9m",
    },

    fg = {
        black 	= "\27[30m",
        red   	= "\27[31m",
        green 	= "\27[32m",
        yellow 	= "\27[33m",
        blue  	= "\27[34m",
        magenta = "\27[35m",
        cyan    = "\27[36m",
        white   = "\27[37m",
        std     = "\27[39m",

        bright_black		= "\27[90m",
        bright_red   	  = "\27[91m",
        bright_green 	  = "\27[92m",
        bright_yellow 	= "\27[93m",
        bright_blue  	  = "\27[94m",
        bright_magenta  = "\27[95m",
        bright_cyan  	  = "\27[96m",
        bright_white 	  = "\27[97m",
        bright_std			= "\27[99m"
    },

    bg = {
				black 	= "\27[40m",
        red   	= "\27[41m",
        green 	= "\27[42m",
        yellow 	= "\27[43m",
        blue  	= "\27[44m",
        magenta = "\27[45m",
        cyan 		= "\27[46m",
        white 	= "\27[47m",
        std			= "\27[49m"
    },
}

-- extrem langer string: 12345678901234567890123456789012345678901234567890 if then else if then else if then    Hello World

-- Cursor-Steuerung
ansi.cursor = {}

function ansi.cursor.clear_line()
    io.write("\27[2K")
end

function ansi.cursor.clear_cursor_eol()
		io.write("\27[0K")
end

function ansi.cursor.clear_until_cursor()
		io.write("\27[1K")
end

function ansi.cursor.home()
    io.write("\27[H")
end

function ansi.cursor.move(row, col)
    io.write(string.format("\27[%d;%dH", row, col))
end

function ansi.cursor.up(n)
    io.write(string.format("\27[%dA", n or 1))
end

function ansi.cursor.down(n)
    io.write(string.format("\27[%dB", n or 1))
end

function ansi.cursor.forward(n)
    io.write(string.format("\27[%dC", n or 1))
end

function ansi.cursor.backward(n)
    io.write(string.format("\27[%dD", n or 1))
end

function ansi.cursor.scroll_down()
  io.write("\27[1T")
end

function ansi.cursor.scroll_up()
  io.write("\27[1S")
end

function ansi.cursor.scroll_left()
  io.write("\27[1 @")
end

function ansi.cursor.scroll_right()
  io.write("\27[1 A")
end

function ansi.cursor.hide()
    io.write("\27[?25l")
end

function ansi.cursor.show()
    io.write("\27[?25h")
end

function ansi.cursor.blink()
    io.write("\27[?12h")
end

function ansi.cursor.save()
    io.write("\27[s")
end

function ansi.cursor.restore()
    io.write("\27[u")
end

function ansi.cursor.get_position()
	io.write("\27[6n")
	io.flush()

	local response = ""

  while true do
		local c = io.read(1)
    if not c then return nil, nil end

    response = response .. c

    if c == "R" then
			break
    end
  end

	local x, y = response:match("\27%[(%d+);(%d+)R")
		
  return tonumber(x), tonumber(y)
end


-- Screen-Steuerung
ansi.screen = {}

function ansi.screen.second()
	io.write("\27[?1049h")
end

function ansi.screen.second_close()
	io.write("\27[?1049l")
end

function ansi.screen.clear_screen()
	io.write("\27[2J")
end

function ansi.screen.scroll_area(begin, ending)
  io.write(string.format("\27[".. begin.. ";" .. ending .."r"))
end

function ansi.screen.reset_scroll_area()
  io.write("\27[r")
end

function ansi.screen.get_screen_size()
	io.write("\27[18t")
	io.flush()

	local response = ""

  while true do
		local c = io.read(1)
    if not c then return nil, nil end

    response = response .. c

    if c == "t" then
			break
    end
  end

	local rows, cols = response:match("\27%[8;(%d+);(%d+)t")

  return tonumber(rows), tonumber(cols)
end

return ansi
