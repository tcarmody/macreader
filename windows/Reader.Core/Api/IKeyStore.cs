namespace Reader.Core.Api;

/// <summary>
/// Where the backend key is kept between launches. On Windows this is
/// Credential Manager; tests keep it in memory.
/// </summary>
public interface IKeyStore
{
    string? Load();
    void Save(string key);
    void Delete();
}
