// SPDX-License-Identifier: GPL-3.0-or-later
using System;
using System.Globalization;

namespace RedStarOS.Services;

/// <summary>A day written out: "Thursday, the 10th of December" (with the year: "… December 2026").</summary>
public static class LongDate
{
    public static string Of(DateTime d, bool year = false)
    {
        int n = d.Day;
        string th = n % 100 is >= 11 and <= 13 ? "th" : (n % 10) switch { 1 => "st", 2 => "nd", 3 => "rd", _ => "th" };
        var c = CultureInfo.InvariantCulture;
        return $"{d.ToString("dddd", c)}, the {n}{th} of {d.ToString("MMMM", c)}" + (year ? d.ToString(" yyyy", c) : "");
    }
}
