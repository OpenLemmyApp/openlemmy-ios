// OpenLemmy's bridge transports (obfs4 and Snowflake) as a C library.
//
// iOS apps can't start other programs, so Tor can't launch lyrebird the usual way
// ("ClientTransportPlugin ... exec lyrebird"). Instead this runs lyrebird's own obfs4 and
// Snowflake client code inside the app, each behind a SOCKS5 listener on 127.0.0.1, and Tor
// is told to use them with "ClientTransportPlugin obfs4 socks5 127.0.0.1:<port>".
//
// The handling of each connection is lyrebird's clientHandler (cmd/lyrebird/lyrebird.go)
// without the parts a process needs (pt.ClientSetup over stdin/stdout, termination monitor,
// outgoing proxy). build-tor.sh copies this file into the verified lyrebird checkout as
// cmd/openlemmy-pt and builds it there, so it uses exactly lyrebird's pinned dependencies.
package main

import "C"

import (
	"errors"
	"io"
	"net"
	"sync"
	"time"

	"gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/lyrebird/common/socks5"
	"gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/lyrebird/transports/base"
	"gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/lyrebird/transports/obfs4"
	"gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/lyrebird/transports/snowflake"
	"golang.org/x/net/proxy"
)

// Set at build time with -ldflags "-X main.lyrebirdVersion=...".
var lyrebirdVersion = "unknown"

var (
	startOnce sync.Once
	startErr  error
	ports     = map[string]int{}
	versionC  *C.char
)

// OpenLemmyPTStart starts the obfs4 and Snowflake listeners once. stateDir is where obfs4
// keeps its state (it must be private to the app). Returns 0, or -1 if they could not start.
//
//export OpenLemmyPTStart
func OpenLemmyPTStart(stateDir *C.char) C.int {
	dir := C.GoString(stateDir)
	startOnce.Do(func() {
		for _, t := range []base.Transport{new(obfs4.Transport), new(snowflake.Transport)} {
			factory, err := t.ClientFactory(dir)
			if err != nil {
				startErr = err
				return
			}
			// Only the loopback address, on a port the system picks.
			ln, err := net.Listen("tcp", "127.0.0.1:0")
			if err != nil {
				startErr = err
				return
			}
			ports[t.Name()] = ln.Addr().(*net.TCPAddr).Port
			go acceptLoop(factory, ln)
		}
	})
	if startErr != nil {
		return -1
	}
	return 0
}

// OpenLemmyPTPort is the local SOCKS port for "obfs4" or "snowflake", or -1.
//
//export OpenLemmyPTPort
func OpenLemmyPTPort(name *C.char) C.int {
	if port, ok := ports[C.GoString(name)]; ok {
		return C.int(port)
	}
	return -1
}

// OpenLemmyPTVersion is the lyrebird version this was built from. Owned by the library.
//
//export OpenLemmyPTVersion
func OpenLemmyPTVersion() *C.char {
	if versionC == nil {
		versionC = C.CString("lyrebird " + lyrebirdVersion)
	}
	return versionC
}

func acceptLoop(f base.ClientFactory, ln net.Listener) {
	for {
		conn, err := ln.Accept()
		if err != nil {
			if errors.Is(err, net.ErrClosed) {
				return
			}
			// Out of file descriptors and the like: wait a moment and keep serving.
			time.Sleep(100 * time.Millisecond)
			continue
		}
		go handle(f, conn)
	}
}

func handle(f base.ClientFactory, conn net.Conn) {
	defer conn.Close()
	// Tor sends the bridge line's arguments (cert=, url=, fronts=, ...) as the SOCKS5
	// username and password; socks5.Handshake turns them into Args.
	req, err := socks5.Handshake(conn)
	if err != nil {
		return
	}
	args, err := f.ParseArgs(&req.Args)
	if err != nil {
		_ = req.Reply(socks5.ReplyGeneralFailure)
		return
	}
	remote, err := f.Dial("tcp", req.Target, proxy.Direct.Dial, args)
	if err != nil {
		_ = req.Reply(socks5.ErrorToReplyCode(err))
		return
	}
	defer remote.Close()
	if err := req.Reply(socks5.ReplySucceeded); err != nil {
		return
	}
	done := make(chan struct{}, 1)
	go func() {
		_, _ = io.Copy(remote, conn)
		_ = remote.Close()
		done <- struct{}{}
	}()
	_, _ = io.Copy(conn, remote)
	_ = conn.Close()
	<-done
}

func main() {}
