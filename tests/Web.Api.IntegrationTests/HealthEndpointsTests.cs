using System.Net;
using System.Net.Http.Json;
using FluentAssertions;
using Xunit;

namespace Web.Api.IntegrationTests;

public class HealthEndpointsTests : IClassFixture<CustomWebApplicationFactory>
{
    private readonly HttpClient _client;

    public HealthEndpointsTests(CustomWebApplicationFactory factory)
    {
        _client = factory.CreateClient();
    }

    [Theory]
    [InlineData("/api/health/live")]
    [InlineData("/api/health/ready")]
    [InlineData("/health")]
    public async Task HealthEndpoint_WhenDatabaseIsAvailable_ShouldReturnHealthy(string path)
    {
        var response = await _client.GetAsync(path);

        response.StatusCode.Should().Be(HttpStatusCode.OK);
        (await response.Content.ReadAsStringAsync()).Should().Be("Healthy");
    }

    [Fact]
    public async Task Version_ShouldReturnVersionAndCommit()
    {
        var response = await _client.GetAsync("/api/version");

        response.StatusCode.Should().Be(HttpStatusCode.OK);
        var content = await response.Content.ReadFromJsonAsync<VersionResponse>();
        content.Should().NotBeNull();
        content!.Version.Should().NotBeNullOrWhiteSpace();
        content.Commit.Should().NotBeNullOrWhiteSpace();
    }
}

public record VersionResponse(string Version, string Commit);
