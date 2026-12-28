package samsungtv

import (
	"context"
	"crypto/rsa"
	"fmt"
	"io"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/thexykril/otakase/internal/adb"
)

// maxData is the piece size that Tizen's own tool asks for.
const maxData = 4096

// developer is the connection a TV in Developer Mode installs apps over. It
// speaks sdb, Tizen's version of Android's adb.
type developer struct{ *adb.Conn }

// openDeveloper connects to a TV in Developer Mode. key is this device's
// own, for a TV that asks who is there.
func (p Places) openDeveloper(ctx context.Context, address string, key *rsa.PrivateKey) (*developer, error) {
	var err error
	// A TV closes a new connection now and then when the last one has only
	// just ended.
	for try := range 3 {
		if try > 0 && !sleep(ctx, 400*time.Millisecond) {
			return nil, ctx.Err()
		}
		var d *developer
		if d, err = p.dialDeveloper(ctx, address, key); err == nil {
			return d, nil
		}
	}
	return nil, err
}

func (p Places) dialDeveloper(ctx context.Context, address string, key *rsa.PrivateKey) (*developer, error) {
	conn, err := adb.Dial(ctx, p.at(address, p.Developer), adb.Options{
		Name: "sdb-net-client", MaxData: maxData, Key: key,
	})
	if err != nil {
		return nil, err
	}
	return &developer{conn}, nil
}

// capability is what the TV says about its developer connection, such as
// platform_version.
func (d *developer) capability(ctx context.Context) (map[string]string, error) {
	defer context.AfterFunc(ctx, d.Close)()
	s, err := d.Open("capability:")
	if err != nil {
		return nil, err
	}
	defer s.Close()
	answer, err := io.ReadAll(s)
	if err != nil || len(answer) < 2 {
		return nil, err
	}
	// The first two bytes are its length.
	said := map[string]string{}
	for line := range strings.Lines(string(answer[2:])) {
		if key, value, ok := strings.Cut(strings.TrimSpace(line), ":"); ok {
			said[key] = value
		}
	}
	return said, nil
}

var duidShape = regexp.MustCompile(`^[A-Za-z0-9]{10,64}$`)

// duid is the name under which a Samsung certificate knows this TV.
func (d *developer) duid(ctx context.Context) (string, error) {
	said, err := d.Shell(ctx, "0 getduid", 10*time.Second, nil)
	if err != nil {
		return "", err
	}
	// Some TVs print a warning before it.
	for line := range strings.Lines(said) {
		if line = strings.TrimSpace(line); duidShape.MatchString(line) {
			return line, nil
		}
	}
	return "", fmt.Errorf("the TV did not give its number: %q", strings.TrimSpace(said))
}

var installing = regexp.MustCompile(`(?i)installing\[(\d{1,3})\]`)

// percent reads how far an install is off one line of it.
func percent(line string) (float64, bool) {
	m := installing.FindStringSubmatch(line)
	if m == nil {
		return 0, false
	}
	n, err := strconv.Atoi(m[1])
	return float64(min(n, 100)) / 100, err == nil
}
