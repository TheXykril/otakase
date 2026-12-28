package samsungtv

import (
	"archive/zip"
	"context"
	"encoding/xml"
	"errors"
	"fmt"
	"os"
	"strings"
	"time"
)

// packageFolder is the only place on a TV that takes a .tpk.
const packageFolder = "/home/owner/share/tmp/sdk_tools/"

// Refusal is a TV's no to an app.
type Refusal struct {
	// Code is one of the constants below.
	Code string
	// Said is what the TV printed.
	Said string
}

func (r *Refusal) Error() string { return "the TV refused the app (" + r.Code + "): " + r.Said }

// Why a TV refuses an app.
const (
	// RefusedSpace means that the TV is full.
	RefusedSpace = "space"
	// RefusedOtherCopy means that the app is on the TV already, signed by
	// somebody else. Only removing that copy helps.
	RefusedOtherCopy = "other_copy"
	// RefusedCertificate means that the TV does not believe the certificate,
	// mostly because its clock is wrong.
	RefusedCertificate = "certificate"
	// RefusedSystem means that the app needs a newer TV system.
	RefusedSystem = "system"
	// RefusedOther is everything else.
	RefusedOther = "other"
)

// judge reads the outcome off what the TV printed. A TV says "failed" in the
// text only; the command itself always ends well.
func judge(said string) error {
	low := strings.ToLower(said)
	has := func(parts ...string) bool {
		for _, part := range parts {
			if strings.Contains(low, part) {
				return true
			}
		}
		return false
	}
	if !has("failed[", "val[fail]", "install failed") {
		if has("install completed", "installing[100]") {
			return nil
		}
		return &Refusal{RefusedOther, strings.TrimSpace(said)}
	}
	code := RefusedOther
	switch {
	case has("failed[116]"):
		code = RefusedSpace
	case has("same id and different certificate", "author certificate not match", "[118, -11]", "[118011]"):
		code = RefusedOtherCopy
	case has("check certificate error"):
		code = RefusedCertificate
	case has("[118, -12]", "[118012]"):
		// Without a reason it is the older TVs' word for another copy.
		code = RefusedOtherCopy
	case has("[118, -4]", "[118, -19]", "[118019]"):
		code = RefusedSystem
	}
	return &Refusal{code, strings.TrimSpace(said)}
}

// packageID is the id of the app in the package at path.
func packageID(path string) (string, error) {
	in, err := zip.OpenReader(path)
	if err != nil {
		return "", err
	}
	defer in.Close()
	f, err := in.Open("tizen-manifest.xml")
	if err != nil {
		return "", err
	}
	defer f.Close()
	var manifest struct {
		Package string `xml:"package,attr"`
	}
	if err := xml.NewDecoder(f).Decode(&manifest); err != nil {
		return "", err
	}
	if manifest.Package == "" || strings.ContainsAny(manifest.Package, " \t\r\n") {
		return "", errors.New("the app file has no usable id")
	}
	return manifest.Package, nil
}

// install puts the signed package at path on the TV. progress gets 0 to 1.
func (d *developer) install(ctx context.Context, path, id string, progress func(float64)) error {
	file, err := os.Open(path)
	if err != nil {
		return err
	}
	defer file.Close()
	info, err := file.Stat()
	if err != nil {
		return err
	}
	// Copying takes about twice as long as installing.
	const copying = 0.65
	target := packageFolder + id + ".tpk"
	if err := d.Push(ctx, file, info.Size(), target, func(p float64) { progress(p * copying) }); err != nil {
		return err
	}
	said, err := d.Shell(ctx, fmt.Sprintf("0 vd_appinstall %s %s", id, target), 3*time.Minute, func(line string) {
		if p, ok := percent(line); ok {
			progress(copying + p*(1-copying))
		}
	})
	if err != nil {
		return err
	}
	return judge(said)
}

// remove takes the app off the TV, with everything it saved there.
func (d *developer) remove(ctx context.Context, id string) error {
	said, err := d.Shell(ctx, "0 vd_appuninstall "+id, time.Minute, nil)
	if err != nil {
		return err
	}
	if strings.Contains(strings.ToLower(said), "fail") {
		return &Refusal{RefusedOther, strings.TrimSpace(said)}
	}
	return nil
}

// launch opens the app on the TV.
func (d *developer) launch(ctx context.Context, id string) error {
	said, err := d.Shell(ctx, "0 was_execute "+id, 20*time.Second, nil)
	if err != nil {
		return err
	}
	if low := strings.ToLower(said); strings.Contains(low, "fail") || strings.Contains(low, "error") {
		return fmt.Errorf("the TV did not open the app: %s", strings.TrimSpace(said))
	}
	return nil
}
