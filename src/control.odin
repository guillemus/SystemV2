package systemv2

import "core:fmt"
import "core:net"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:sys/posix"
import "core:thread"
import "core:time"
import sdl "vendor:sdl3"

// SV2_CONTROL=1 (or a port) lets another program drive the app as it runs:
// `systemv2 ctl STEP...` sends script steps (see script.odin) and prints what
// they said once they're done. Between calls the app idles as it does for a
// person, so its timings and memory are the real ones.

CONTROL_PORT :: 47421

Frame_Note :: struct {
	at:    f64, // ms since the steps came
	gap:   f64, // ms since the frame before
	work:  f64, // ms drawing the frame, GPU submit included
	input: bool,
}

Control :: struct {
	on:       bool,
	lock:     sync.Mutex,
	asked:    string, // steps sent and not yet taken up, under lock
	answered: sync.Sema,
	reply:    strings.Builder,
	running:  bool,
	started:  f64,
	last_at:  f64,
	quit:     bool, // once the reply is sent
	frames:   [dynamic]Frame_Note, // of the steps running
	last:     [dynamic]Frame_Note, // of the steps before, for "frames"
}

control: Control

control_port :: proc() -> int {
	v := os.get_env("SV2_CONTROL", context.temp_allocator)
	if p, ok := strconv.parse_int(v); ok && p > 1 do return p
	return CONTROL_PORT
}

control_wanted :: proc() -> bool {
	return os.get_env("SV2_CONTROL", context.temp_allocator) != ""
}

control_init :: proc() {
	if !control_wanted() do return
	control.on = true
	port := control_port()
	sock, err := net.listen_tcp({net.IP4_Loopback, port})
	// A copy just told to quit may still hold the port for a moment.
	for try := 1; err != nil; try += 1 {
		if try == 50 {
			fmt.eprintfln("systemv2: can't listen on port %d: %v", port, err)
			os.exit(1)
		}
		time.sleep(100 * time.Millisecond)
		sock, err = net.listen_tcp({net.IP4_Loopback, port})
	}
	fmt.printfln("systemv2: controlled on port %d", port)
	thread.create_and_start_with_poly_data(sock, control_serve, self_cleanup = true)
}

// control_serve takes one connection at a time: a line of steps in, what
// they said back.
@(private = "file")
control_serve :: proc(sock: net.TCP_Socket) {
	buf: [64 * 1024]u8
	for {
		c, _, err := net.accept_tcp(sock)
		if err != nil do continue
		n := 0
		for n < len(buf) {
			k, rerr := net.recv_tcp(c, buf[n:])
			if rerr != nil || k == 0 do break
			n += k
			if buf[n - 1] == '\n' do break
		}
		sync.mutex_lock(&control.lock)
		control.asked = strings.clone(strings.trim_space(string(buf[:n])))
		sync.mutex_unlock(&control.lock)
		e: sdl.Event
		e.type = .USER
		_ = sdl.PushEvent(&e)
		sync.sema_wait(&control.answered)
		out := transmute([]u8)strings.to_string(control.reply)
		for len(out) > 0 {
			k, serr := net.send_tcp(c, out)
			if serr != nil do break
			out = out[k:]
		}
		net.close(c)
	}
}

say :: proc(format: string, args: ..any) {
	if control.on do fmt.sbprintfln(&control.reply, format, ..args)
	else do fmt.printfln(format, ..args)
}

// control_frame runs after each frame with how long it took: it notes the
// frame, takes up steps that came in, and answers once they're done.
control_frame :: proc(work_ms: f64) {
	if !control.on do return
	t := now()
	if control.running {
		append(&control.frames, Frame_Note{at = (t - control.started) * 1000, gap = (t - control.last_at) * 1000, work = work_ms, input = plat.input})
	}
	control.last_at = t
	if control.running do return

	sync.mutex_lock(&control.lock)
	asked := control.asked
	control.asked = ""
	sync.mutex_unlock(&control.lock)
	if asked == "" do return
	for s in script.steps do delete(s)
	clear(&script.steps)
	for part in strings.split(asked, ";", context.temp_allocator) {
		if p := strings.trim_space(part); p != "" do append(&script.steps, strings.clone(p))
	}
	delete(asked)
	script.at = 0
	script.on = true
	strings.builder_reset(&control.reply)
	clear(&control.frames)
	control.started = t
	control.running = true
}

// control_done answers the steps, with how their frames went.
control_done :: proc() {
	script.on = false
	control.running = false
	slow, sum: f64
	for f in control.frames {
		slow = max(slow, f.work)
		sum += f.work
	}
	nf := max(len(control.frames), 1)
	say("done in %.0f ms: %d frames, %.2f ms of work a frame on average, slowest %.2f ms", (now() - control.started) * 1000, len(control.frames), sum / f64(nf), slow)
	control.last, control.frames = control.frames, control.last
	sync.sema_post(&control.answered)
	if control.quit do plat.quit = true
}

// control_step runs the steps for watching the app. state says where it is,
// frames the timings of the steps sent before, mem how much memory it holds,
// bench:N draws N frames back to back and times them, quit quits.
control_step :: proc(cmd, arg: string) -> bool {
	switch cmd {
	case "state":
		at := fmt.tprintf("%v", app.screen)
		#partial switch app.screen {
		case .Board:
			at = fmt.tprintf("board %q, %v view", note(app.board).title, app.view)
		case .Page:
			at = fmt.tprintf("page %q", note(app.page).title)
		}
		say("at %s", at)
		if app.peek != 0 do say("peek %q", note(app.peek).title)
		if app.search do say("searching %q in %v", app.query, app.scope)
		say("focused field %v, hot %v, %d notes, %d log lines", ed.id != 0, ui.hot != 0, len(db.notes) - 1, len(db.logs))
		say("window %.0fx%.0f points at %.2fx: a shot's pixels times %.2f are points", plat.w, plat.h, plat.density, 1 / plat.density)
	case "frames":
		say("     at       gap      work  input")
		for f in control.last do say("%7.1f  %8.1f  %8.2f  %v", f.at, f.gap, f.work, f.input)
	case "mem":
		ru: posix.rusage
		posix.getrusage(.SELF, &ru)
		say("peak resident %.1f MB; glyph atlas %d of %d rows used", f64(ru.ru_maxrss) / (1024 * 1024), atlas.top, ATLAS_SIZE)
	case "bench":
		n, _ := strconv.parse_int(arg)
		script.bench = max(n, 1)
		script.bench_sum, script.bench_max = 0, 0
		script.bench_n = 0
	case "quit":
		control.quit = true
		if !control.on do plat.quit = true
	case:
		return false
	}
	return true
}

// ctl_main is `systemv2 ctl STEP...`: it sends the steps to the app
// listening and prints its reply.
ctl_main :: proc() -> int {
	if len(os.args) < 3 {
		fmt.eprintln("usage: systemv2 ctl STEP... (to an app run with SV2_CONTROL=1)")
		return 2
	}
	line := fmt.tprintf("%s\n", strings.join(os.args[2:], ";", context.temp_allocator))
	sock: net.TCP_Socket
	for try := 0;; try += 1 {
		s, err := net.dial_tcp_from_endpoint({net.IP4_Loopback, control_port()})
		if err == nil {
			sock = s
			break
		}
		if try == 300 {
			fmt.eprintfln("systemv2: nothing listens on port %d: %v", control_port(), err)
			return 1
		}
		time.sleep(100 * time.Millisecond)
	}
	defer net.close(sock)
	_ = net.set_option(sock, .Receive_Timeout, 60 * time.Second)
	_, _ = net.send_tcp(sock, transmute([]u8)line)
	buf: [16 * 1024]u8
	for {
		k, err := net.recv_tcp(sock, buf[:])
		if err != nil || k == 0 do break
		os.write(os.stdout, buf[:k])
	}
	return 0
}
