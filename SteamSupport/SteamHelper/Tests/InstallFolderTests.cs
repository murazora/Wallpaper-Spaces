// SPDX-License-Identifier: GPL-2.0-or-later
using DepotDownloader;
using Xunit;

public class InstallFolderTests
{
    [Theory]
    [InlineData("project.json")]
    [InlineData("materials/workshop/123/a.tex")]
    [InlineData(@"materials\a.tex")]
    [InlineData("a..b/c..")]
    public void KeepsNamesInsideTheFolder(string name)
    {
        Assert.True(ContentDownloader.IsInsideInstallFolder(name));
    }

    [Theory]
    [InlineData("")]
    [InlineData("/Users/username/Library/LaunchAgents/x.plist")]
    [InlineData("../x")]
    [InlineData("a/../../x")]
    [InlineData(@"..\x")]
    [InlineData(@"\x")]
    [InlineData("a/..")]
    public void RefusesNamesOutsideTheFolder(string name)
    {
        Assert.False(ContentDownloader.IsInsideInstallFolder(name));
    }
}
