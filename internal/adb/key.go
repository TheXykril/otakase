package adb

import (
	"crypto/rand"
	"crypto/rsa"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/base64"
	"encoding/binary"
	"math/big"
	"time"
)

// tlsConfig is this side of a TLS connection to a TV. The TV looks only at
// whose key it is.
func tlsConfig(key *rsa.PrivateKey) (*tls.Config, error) {
	name := pkix.Name{CommonName: "Otakase"}
	made := time.Now().Add(-24 * time.Hour)
	certificate, err := x509.CreateCertificate(rand.Reader, &x509.Certificate{
		SerialNumber: big.NewInt(1), Subject: name, Issuer: name,
		NotBefore: made, NotAfter: made.AddDate(10, 0, 0),
		BasicConstraintsValid: true, IsCA: true,
		KeyUsage: x509.KeyUsageCertSign | x509.KeyUsageDigitalSignature,
	}, &x509.Certificate{Subject: name}, &key.PublicKey, key)
	if err != nil {
		return nil, err
	}
	mine := tls.Certificate{Certificate: [][]byte{certificate}, PrivateKey: key}
	return &tls.Config{
		MinVersion: tls.VersionTLS13,
		// A TV makes its certificate up by itself, so there is nothing to
		// check it against. The six digits prove who is there.
		InsecureSkipVerify: true,
		// The TV names no authority that this one could match.
		GetClientCertificate: func(*tls.CertificateRequestInfo) (*tls.Certificate, error) { return &mine, nil },
	}, nil
}

// publicKey writes a 2048 bit key the way adb and sdb pass it on.
func publicKey(key *rsa.PublicKey) []byte {
	const words = 64
	n := key.N
	whole := new(big.Int).Lsh(big.NewInt(1), 32)
	n0 := new(big.Int).ModInverse(new(big.Int).Mod(n, whole), whole)
	n0.Sub(whole, n0)
	rr := new(big.Int).Exp(big.NewInt(2), big.NewInt(2*32*words), n)

	b := binary.LittleEndian.AppendUint32(nil, words)
	b = binary.LittleEndian.AppendUint32(b, uint32(n0.Uint64()))
	for _, number := range []*big.Int{n, rr} {
		big := number.FillBytes(make([]byte, 4*words))
		for i := len(big) - 1; i >= 0; i-- {
			b = append(b, big[i])
		}
	}
	b = binary.LittleEndian.AppendUint32(b, uint32(key.E))
	return append([]byte(base64.StdEncoding.EncodeToString(b)), " otakase@otakase\x00"...)
}
