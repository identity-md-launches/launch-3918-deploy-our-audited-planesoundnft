// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Strings} from "@openzeppelin/contracts/utils/Strings.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";

/// @dev Beats increase clockwise from twelve o'clock. Each voice has a stable colour.
library RhythmCard {
    using Strings for uint256;

    function ring(uint256 index, uint8 voice, uint8 pulses, int8 rotation, bool muted)
        internal
        pure
        returns (string memory)
    {
        string[7] memory palette = ["75F4D3", "FFD47D", "FDA284", "FF80B7", "C4ABFF", "88B6FF", "CAED80"];
        string memory radius = (204 - 24 * index).toString();
        // +120 is a whole number of turns and makes the argument non-negative.
        uint256 offset = SafeCast.toUint256(120 + int256(rotation)) % 12;
        string memory steps;
        for (uint256 beat; beat < 12; ++beat) {
            // The accumulator wraps exactly 'pulses' times per turn, including beat zero for nonzero pulses.
            bool hit = (beat * pulses) % 12 < pulses;
            steps = string.concat(
                steps,
                '<circle transform="rotate(',
                (((beat + offset) % 12) * 30).toString(),
                ')" cy="-',
                radius,
                hit ? '" r="8"/>' : '" r="2" opacity=".45"/>'
            );
        }
        return string.concat(
            '<g fill="#',
            palette[voice],
            muted ? '" opacity=".32">' : '">',
            '<circle r="',
            radius,
            '" fill="none" stroke="#455064" stroke-width="1"/>',
            steps,
            "</g>"
        );
    }

    function card(string memory id, string memory name, string memory scale, uint256 count, string memory rings)
        internal
        pure
        returns (string memory)
    {
        return string.concat(
            '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 600 720" width="600" height="720" ',
            'font-family="monospace" fill="#F2F6FC">',
            '<rect width="600" height="720" fill="#0C1220"/>',
            '<path stroke="#334155" d="M32 66H568M32 556H568"/>',
            '<g font-size="16"><text x="32" y="43" letter-spacing="3">TILED PLANES</text>',
            '<text x="568" y="43" text-anchor="end" fill="#75F4D3">SOUND / ',
            id,
            "</text></g>",
            '<g transform="translate(300 310)">',
            '<circle r="219" fill="#101929" stroke="#273247"/>',
            '<g fill="#91A2BA" text-anchor="middle" font-size="13">',
            '<text y="-225">12</text><text x="232" y="5">03</text><text y="235">06</text>',
            '<text x="-232" y="5">09</text></g>',
            rings,
            '<path fill="#75F4D3" d="M-29 -11L0 -26 29 -11 0 4Z"/>',
            '<path stroke="#75F4D3" stroke-width="3" fill="none" d="M-29 0L0 15 29 0M-29 11L0 26 29 11"/></g>',
            _title(bytes(name)),
            '<g fill="#91A2BA" font-size="16"><text x="32" y="685">',
            scale,
            " / ",
            count == 1 ? "1 layer" : string.concat(count.toString(), " layers"),
            '</text><text x="568" y="685" text-anchor="end">12 beats / base 10/27 s</text></g></svg>'
        );
    }

    /// @dev The name validator excludes XML delimiters except ampersand. Wrap at 32 ASCII characters.
    function _title(bytes memory name) private pure returns (string memory) {
        string memory result = '<text x="32" y="602" xml:space="preserve" font-size="24">';
        for (uint256 i; i < name.length; ++i) {
            if (i == 32) result = string.concat(result, '<tspan x="32" dy="30">');
            if (name[i] == "&") result = string.concat(result, "&amp;");
            else result = string(bytes.concat(bytes(result), name[i]));
        }
        return string.concat(result, name.length > 32 ? "</tspan></text>" : "</text>");
    }
}
