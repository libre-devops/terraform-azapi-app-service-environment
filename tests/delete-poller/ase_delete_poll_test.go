package clients

// Replays the ASE delete responses seen live (azurerm 5.16.0, 19 December 2026) against azapi's
// ResourceClient.Delete and the azcore poller azapi vendors, using a local TLS server. Nothing
// reaches Azure, and the container below has no network.
//
// It is not part of this module's build: it runs inside the azapi provider's source. To check a new
// azapi release before raising the module's provider constraint:
//
//	git clone --depth 1 --branch v2.14.0 https://github.com/Azure/terraform-provider-azapi
//	cp ase_delete_poll_test.go terraform-provider-azapi/internal/clients/
//	podman run --rm --network none -v "$PWD/terraform-provider-azapi:/src:Z" -w /src \
//	  -e GOFLAGS=-mod=vendor -e GOTOOLCHAIN=local docker.io/library/golang:1.27-alpine \
//	  go test ./internal/clients/ -run TestAseDelete -v -count=1
//
// Both tests passed on azapi 2.14.0 (azcore v1.23.2): a 404 from the operation URL comes back from
// Delete as a 404 error, which azapi_resource's Delete treats as success; an empty 200 is success.

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/Azure/azure-sdk-for-go/sdk/azcore"
	"github.com/Azure/azure-sdk-for-go/sdk/azcore/arm"
	"github.com/Azure/azure-sdk-for-go/sdk/azcore/cloud"
	"github.com/Azure/azure-sdk-for-go/sdk/azcore/policy"
	"github.com/Azure/terraform-provider-azapi/utils"
)

type fakeCred struct{}

func (fakeCred) GetToken(context.Context, policy.TokenRequestOptions) (azcore.AccessToken, error) {
	return azcore.AccessToken{Token: "fake", ExpiresOn: time.Now().Add(time.Hour)}, nil
}

const aseID = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-test/providers/Microsoft.Web/hostingEnvironments/ase-test"

// finalPoll is what the operation URL answers after two 202s: 404 (run 3) or an empty 200 (run 2).
func runDelete(t *testing.T, finalPoll int) (error, []string) {
	var polls int32
	var log []string
	var srv *httptest.Server
	srv = httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		log = append(log, r.Method+" "+r.URL.Path+"?"+r.URL.RawQuery)
		switch {
		case r.Method == http.MethodDelete && r.URL.Path == aseID:
			w.Header().Set("Location", srv.URL+aseID+"/operations/op1?api-version=2022-03-01")
			w.Header().Set("Retry-After", "1")
			w.WriteHeader(http.StatusAccepted)
		case r.Method == http.MethodGet && r.URL.Path == aseID+"/operations/op1":
			n := atomic.AddInt32(&polls, 1)
			if n <= 2 {
				w.Header().Set("Retry-After", "1")
				w.WriteHeader(http.StatusAccepted)
				return
			}
			if finalPoll == http.StatusNotFound {
				w.Header().Set("Content-Type", "application/json")
				w.Header().Set("x-ms-failure-cause", "gateway")
				w.WriteHeader(http.StatusNotFound)
				_, _ = w.Write([]byte(`{"error":{"code":"ResourceNotFound","message":"The Resource 'Microsoft.Web/hostingEnvironments/ase-test' under resource group 'rg-test' was not found."}}`))
				return
			}
			w.WriteHeader(finalPoll)
		default:
			w.WriteHeader(http.StatusTeapot)
		}
	}))
	defer srv.Close()

	opt := &arm.ClientOptions{}
	opt.Cloud = cloud.Configuration{
		ActiveDirectoryAuthorityHost: srv.URL,
		Services: map[cloud.ServiceName]cloud.ServiceConfiguration{
			cloud.ResourceManager: {Endpoint: srv.URL, Audience: srv.URL},
		},
	}
	opt.Transport = srv.Client()
	opt.Retry = policy.RetryOptions{MaxRetries: 3}
	client, err := NewResourceClient(fakeCred{}, opt)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	_, err = client.Delete(ctx, aseID, "2022-03-01", RequestOptions{QueryParameters: map[string]string{"forceDelete": "false"}})
	return err, log
}

func TestAseDeleteOperationUrl404(t *testing.T) {
	start := time.Now()
	err, log := runDelete(t, http.StatusNotFound)
	t.Logf("requests: %s", strings.Join(log, " | "))
	t.Logf("client.Delete returned after %s: %v", time.Since(start).Round(time.Second), err)
	if err == nil {
		t.Fatal("expected the poll 404 to surface as an error from client.Delete")
	}
	// azapi_resource.go:1333 suppresses exactly this.
	if !utils.ResponseErrorWasNotFound(err) {
		t.Fatalf("expected a 404 ResponseError that azapi_resource Delete ignores, got %v", err)
	}
	t.Log("ResponseErrorWasNotFound(err) = true, so azapi_resource Delete reports success")
}

func TestAseDeleteOperationUrlEmpty200(t *testing.T) {
	err, log := runDelete(t, http.StatusOK)
	t.Logf("requests: %s", strings.Join(log, " | "))
	if err != nil {
		t.Fatalf("expected success on an empty 200, got %v", err)
	}
}
