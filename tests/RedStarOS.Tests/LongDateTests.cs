// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using RedStarOS.Services;
using Xunit;

namespace RedStarOS.Tests;

public class LongDateTests
{
    [Theory]
    [InlineData(1, "1st"), InlineData(2, "2nd"), InlineData(3, "3rd"), InlineData(4, "4th"), InlineData(11, "11th"),
     InlineData(12, "12th"), InlineData(13, "13th"), InlineData(21, "21st"), InlineData(22, "22nd"), InlineData(23, "23rd"),
     InlineData(31, "31st")]
    public void Ordinals(int day, string expected) =>
        Assert.Equal(expected, LongDate.Of(new DateTime(2026, 12, day)).Split(' ')[2]);

    [Fact]
    public void WrittenOut()
    {
        Assert.Equal("Thursday, the 10th of December", LongDate.Of(new DateTime(2026, 12, 10)));
        Assert.Equal("Thursday, the 10th of December 2026", LongDate.Of(new DateTime(2026, 12, 10), true));
    }
}
