function lut = pd_acs_lut()
%PD_ACS_LUT Precomputed 64-state 802.11 BCC ACS predecessor & branch-cost LUT.

persistent cachedLut
if isempty(cachedLut)
    prev0 = zeros(64, 1);
    prev1 = zeros(64, 1);
    bCost0 = zeros(64, 4);
    bCost1 = zeros(64, 4);

    for nextState = 0:63
        input = bitshift(nextState, -5);
        pBase = bitand(bitshift(nextState, 1), 63);
        prev0(nextState + 1) = pBase + 1;
        prev1(nextState + 1) = pBase + 2;
        for p = 0:1
            state = pBase + p;
            d1 = bitand(state, 1);
            d2 = bitand(bitshift(state, -1), 1);
            d4 = bitand(bitshift(state, -3), 1);
            d5 = bitand(bitshift(state, -4), 1);
            d6 = bitand(bitshift(state, -5), 1);
            e0 = mod(input + d1 + d2 + d4 + d5, 2);
            e1 = mod(input + d1 + d4 + d5 + d6, 2);
            for rx = 0:3
                rx0 = bitshift(rx, -1);
                rx1 = bitand(rx, 1);
                cost = double(e0 ~= rx0) + double(e1 ~= rx1);
                if p == 0
                    bCost0(nextState + 1, rx + 1) = cost;
                else
                    bCost1(nextState + 1, rx + 1) = cost;
                end
            end
        end
    end

    cachedLut.prev0 = prev0;
    cachedLut.prev1 = prev1;
    cachedLut.bCost0 = bCost0;
    cachedLut.bCost1 = bCost1;
end

lut = cachedLut;
end
