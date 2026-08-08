using System.Net;
using System.Net.Http.Json;
using Daymark.Api.Endpoints; // Points to your DTOs
using FluentAssertions;
using Xunit;

namespace Web.Api.IntegrationTests;

// IClassFixture tells xUnit to share the same WebApplicationFactory (and database) across all tests in this class
public class AuthEndpointsTests : IClassFixture<CustomWebApplicationFactory>
{
    private readonly HttpClient _client;

    public AuthEndpointsTests(CustomWebApplicationFactory factory)
    {
        // This creates an HTTP client configured to talk to our in-memory API
        _client = factory.CreateClient();
    }

    [Fact]
    public async Task Register_WithValidData_ShouldReturnOkAndToken()
    {
        // Arrange: Prepare the JSON payload
        var request = new RegisterRequest(
            "testuser@daymark.com", 
            "StrongPassword123!", 
            "Test User", 
            "Test Workspace"
        );

        // Act: Send a real HTTP POST request to the endpoint
        var response = await _client.PostAsJsonAsync("/api/auth/register", request);

        // Assert: Check the HTTP status code
        response.StatusCode.Should().Be(HttpStatusCode.OK);

        // Assert: Ensure we got a JSON response with our mock token
        var content = await response.Content.ReadFromJsonAsync<RegisterResponse>();
        content.Should().NotBeNull();
        content!.Token.Should().Be("mock-jwt-token-replace-me");
        content.Message.Should().Be("Registration successful.");
    }
}

// A helper record to deserialize the JSON response in the test
public record RegisterResponse(string Token, Guid WorkspaceId, string Message);