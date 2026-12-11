package main

import (
	"bufio"
	"errors"
	"fmt"
	"hash/fnv"
	"io"
	"net"
	"os"
	"path/filepath"
	"strconv"
	"strings"

	"systemv2/db"
)

// The socket. One connection a command: the client sends its args and stdin, each as "length\n"
// then the bytes, then shuts its side; the app answers "code\n" and what the command printed.

func socketPath() string {
	path := db.Path()
	if path == ":memory:" {
		return ""
	}
	if abs, err := filepath.Abs(path); err == nil {
		path = abs
	}
	s := path + ".sock"
	// Socket paths are short on macOS.
	if len(s) >= 100 {
		h := fnv.New32a()
		h.Write([]byte(path))
		s = fmt.Sprintf("/tmp/systemv2-%x.sock", h.Sum32())
	}
	return s
}

func dial() (*net.UnixConn, error) {
	path := socketPath()
	if path == "" {
		return nil, errors.New("no socket for a store in memory")
	}
	return net.DialUnix("unix", nil, &net.UnixAddr{Name: path, Net: "unix"})
}

// appAnswers reports whether the app is running on this store.
func appAnswers() bool {
	conn, err := dial()
	if err != nil {
		return false
	}
	conn.Close()
	return true
}

// cliSend hands a command to the app, if it's running.
func cliSend(args []string, input string) (out string, code int, ok bool) {
	conn, err := dial()
	if err != nil {
		return "", 0, false
	}
	defer conn.Close()

	var b strings.Builder
	fmt.Fprintf(&b, "%d\n", len(args))
	for _, a := range args {
		fmt.Fprintf(&b, "%d\n%s", len(a), a)
	}
	fmt.Fprintf(&b, "%d\n%s", len(input), input)
	if _, err := io.WriteString(conn, b.String()); err != nil {
		return "", 0, false
	}
	conn.CloseWrite()

	reply, _ := io.ReadAll(conn)
	head, out, found := strings.Cut(string(reply), "\n")
	if !found {
		return "systemv2: the app hung up\n", 1, true
	}
	code, _ = strconv.Atoi(head)
	return out, code, true
}

const maxCommand = 64 << 20

func readCommand(r *bufio.Reader) (args []string, input string, err error) {
	number := func() (int, error) {
		line, err := r.ReadString('\n')
		if err != nil {
			return 0, err
		}
		n, err := strconv.Atoi(strings.TrimSuffix(line, "\n"))
		if err == nil && (n < 0 || n > maxCommand) {
			err = errors.New("bad length")
		}
		return n, err
	}
	chunk := func() (string, error) {
		n, err := number()
		if err != nil {
			return "", err
		}
		data := make([]byte, n)
		_, err = io.ReadFull(r, data)
		return string(data), err
	}
	count, err := number()
	if err != nil {
		return nil, "", err
	}
	for range count {
		a, err := chunk()
		if err != nil {
			return nil, "", err
		}
		args = append(args, a)
	}
	input, err = chunk()
	return args, input, err
}

// serve listens for commands while the app runs, running each through onMain.
func serve(onMain func(func())) (stop func(), err error) {
	path := socketPath()
	if path == "" {
		return func() {}, nil
	}
	if appAnswers() {
		return nil, fmt.Errorf("already open, answering on %s", path)
	}
	os.Remove(path)
	listener, err := net.Listen("unix", path)
	if err != nil {
		return nil, fmt.Errorf("can't listen on %s: %w", path, err)
	}
	go func() {
		for {
			conn, err := listener.Accept()
			if errors.Is(err, net.ErrClosed) {
				return
			}
			if err != nil {
				continue
			}
			args, input, err := readCommand(bufio.NewReader(conn))
			reply := "2\nsystemv2: garbled command\n"
			if err == nil && len(args) > 0 {
				onMain(func() {
					// An undo step of its own.
					commit(pickRun())
					out, code := cliRun(args, input)
					commit("")
					reply = fmt.Sprintf("%d\n%s", code, out)
				})
			}
			io.WriteString(conn, reply)
			conn.Close()
		}
	}()
	return func() { listener.Close() }, nil
}
