-- Item categories from "BetterBags Bears Ultimate" (Bearesquishy, https://github.com/N6REJ/BetterBags_Bears_Ultimate),
-- merged and converted for MeredanUI (item ID -> English category key). Only the IDs that exist in
-- WoW Forever are left; the rest of the list (poisons, stones, oils, reagents, keys ...) is our own,
-- checked against the Forever item table.
--
-- MIT License - Copyright (c) Bearesquishy
-- Permission is hereby granted, free of charge, to any person obtaining a copy of this software and
-- associated documentation files (the "Software"), to deal in the Software without restriction, including
-- without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
-- copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the
-- following conditions: The above copyright notice and this permission notice shall be included in all
-- copies or substantial portions of the Software.
-- THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT
-- LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO
-- EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
-- IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR
-- THE USE OR OTHER DEALINGS IN THE SOFTWARE.
local ns = MeredanUI_NS -- the base's namespace (this file is in a module addon)
if not (ns and ns.ModuleLoaded) then return end -- older mUI base (half update): stay asleep

-- category -> item IDs; the bags build a lookup table from this on first open
ns.BAG_CATEGORY_ITEMS = {
    ["Conjured"] = { 5509,5510,5511,5512,9421,19004,19005,19006,19007,19008,19009,19010,19011,19012,19013,5232,16892,16893,16895,16896,5513,5514,8007,8008 },
    ["Currency"] = { 21100 },
    ["Engineering"] = { 4358,4360,4365,4367,4370,4374,4378,4380,4384,4390,4394,4395,4398,4852,6714,10507,10514,10562,10586,10646,15993,16005,16040,18588,18594,18641,260792,260793,260795,260797,260798,260800,260803,260805,260809,260814,260816,260817,260818,260830 },
    ["Hearthstones"] = { 6948,17690,17691,17900,17901,17902,17903,17904,17905,17906,17907,17908,17909 },
    ["Keys"] = { 7388,8444,15869,15870,15871,15872,18250,20022,282285,2629,2719,3467,3499,3704,3930,4103,4483,4484,4485,4882,5020,5050,5089,5396,5397,5475,5851,5916,5937,6207,6208,6209,6210,6893,7146,7923,8072,9249,9299,10460,10757,11000,11078,11079,11085,11115,11140,11197,11602,12143,12144,12301,12382,12973,13302,13303,13304,13305,13306,13307,13704,13873,15874,16308,17242,17262,18249,18266,18268,21761,21762,206966,206975,208005,208007,208749,209030,209608,210209,210212,210213,210963,210968,211471,211482,214435,216523,221191,221324,228189,228912,230008,231909,232324,232652,235785,237011,237196,237230,238802,240836,243177,245675,263992,267089,267412,271721,274093,277136,277507,281350,281352,281358,281359 },
    ["Oils"] = { 3824,3829,20744,20745,20746,20747,20748,20749,20750,23123,287979 },
    ["Pets"] = { 21310 },
    ["Poisons"] = { 6947,6949,6950,8926,8927,8928,2892,2893,8984,8985,20844,3775,3776,5237,6951,9186,10918,10920,10921,10922 },
    ["Reagents"] = { 6265,5565,16583,17020,17031,17032,17028,17029,17021,17026,17034,17035,17036,17037,17038,21177,17033,17030,5175,5176,5177,5178,5140,5530,5060,2928,2930,3777,5173,8923,8924 },
    ["Stones"] = { 2862,2863,2871,7964,12404,18262,23122,287978,287980,3239,3240,3241,7965,12643 },
    ["Vendor"] = { 10647,2325,2604,2605,4340,4341,4342,6260,6261,10290,3371,3372,8925,18256,2880,3466,2678,2692,3713 },
}
