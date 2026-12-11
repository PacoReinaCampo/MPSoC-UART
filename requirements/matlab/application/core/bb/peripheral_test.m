% BackBone UART bus adapter and self-test.
classdef peripheral_uart_bb < peripheral_design

    properties (Constant)
        PER_ADDR_WIDTH = 14;
        PER_DATA_WIDTH = 16;
        PER_WE_WIDTH = 2;
    end

    properties (SetAccess = private)
        data_high = uint32(0)
        last_error = ''
    end

    methods
        % Initialize the UART and the BackBone interface state.
        function obj = peripheral_uart_bb(config, base_addr)
            if nargin < 1
                config = struct();
            end
            if nargin < 2
                base_addr = hex2dec('180');
            end
            obj@peripheral_design(config, base_addr);
            assert(obj.base_addr+35 < 32768, 'UART:Config', 'BackBone register window exceeds address space');
        end

        % Preview the selected read halfword without consuming an RX FIFO entry.
        function d = evaluate(obj, varargin)
            s = obj.inputs(struct('per_en', false, 'per_addr', 0, 'per_we', 0, 'puc_rst', false), varargin{:});
            d = uint32(0);
            if s.puc_rst || ~s.per_en || s.per_we ~= 0
                return;
            end
            try
                [~, r, high] = obj.address(s.per_addr);
                if r == obj.DATA && high
                    d = obj.data_high;
                else
                    d = bitand(bitshift(obj.peek_reg(r), -8*high), uint32(65535));
                end
            catch exc
                if ~strcmp(exc.identifier, 'UART:Decode')
                    rethrow(exc);
                end
            end
        end

        % Service the selected halfword and consume one RX entry on a low-half DATA read.
        function o = tick(obj, varargin)
            s = obj.inputs(struct('per_en', false, 'per_addr', 0, 'per_din', 0, 'per_we', 0, ...
                'puc_rst', false, 'rx', 1), varargin{:});
            if s.puc_rst
                obj.reset_core();
                obj.data_high = uint32(0);
                obj.last_error = '';
            end
            o = struct('per_dout', obj.evaluate('per_en', s.per_en, 'per_addr', s.per_addr, ...
                'per_we', s.per_we, 'puc_rst', s.puc_rst), 'tx', obj.tx, 'irq', obj.irq);
            if s.puc_rst
                return;
            end
            obj.last_error = '';
            if s.per_en
                try
                    [a, r, high] = obj.address(s.per_addr);
                    validateattributes(s.per_we, {'numeric', 'logical'}, {'scalar', 'integer', '>=', 0, '<=', 3});
                    validateattributes(s.per_din, {'numeric'}, {'scalar', 'integer', '>=', 0, '<=', 65535});
                    if s.per_we ~= 0
                        obj.write_word(a, bitshift(uint32(s.per_din), 8*high), bitshift(uint32(s.per_we), high));
                    elseif r == obj.DATA && ~high
                        % Low half pops once; high half holds flags for the same word.
                        obj.data_high = bitshift(obj.read_reg(r), -16);
                    end
                catch exc
                    if ~obj.is_bus_error(exc)
                        rethrow(exc);
                    end
                    if ~strcmp(exc.identifier, 'UART:Decode')
                        obj.last_error = exc.message;
                    end
                end
            end
            tick@peripheral_design(obj, s.rx);
        end

        % Write a UART register through the bus adapter.
        function write(obj, offset, data)
            validateattributes(data, {'numeric'}, {'scalar', 'integer', '>=', 0, '<=', 4294967295});
            % BAUD and FRAME halfword writes are individually validated.
            for h = 0:1
                obj.tick('per_en', true, 'per_addr', (obj.base_addr+offset+2*h)/2, ...
                    'per_we', 3, 'per_din', bitand(bitshift(uint32(data), -16*h), uint32(65535)));
                assert(isempty(obj.last_error), 'UART:Access', 'BackBone write failed: %s', obj.last_error);
            end
        end

        % Read a UART register through the bus adapter.
        function d = read(obj, offset)
            lo = obj.tick('per_en', true, 'per_addr', (obj.base_addr+offset)/2);
            hi = obj.tick('per_en', true, 'per_addr', (obj.base_addr+offset+2)/2);
            d = bitor(lo.per_dout, bitshift(hi.per_dout, 16));
        end
    end

    methods (Access = private)
        % Decode the word address to a register and select its low or high half.
        function [a, r, h] = address(obj, word_addr)
            a = double(word_addr);
            assert(isscalar(a) && isfinite(a) && a == floor(a) && a >= 0 && a < 16384, 'UART:Decode', 'Invalid word address');
            a = 2*a;
            r = obj.decode(a);
            h = mod(a-obj.base_addr, 4);
        end
    end

    methods (Static)
        % Verify bus writes, serial loopback, RX FIFO reads, and interrupt clearing.
        % Exercise word-address decoding, DATA read side effects, and reset.
        function self_test()
            b = peripheral_uart_bb(struct('clock_hz', 1000000, 'baud_rate', 100000));
            b.bus_loopback_check(b, @(a, d)b.write(a, d), @(a)b.read(a));
            b.write(0, 18);
            b.write(0, 52);
            for k = 1:b.transfer_cycles(2)
                b.tick();
            end
            a = b.base_addr/2;
            for k = 1:3
                assert(b.evaluate('per_en', true, 'per_addr', a) == 18);
            end
            assert(b.rx_level == 2);
            o = b.tick('per_en', true, 'per_addr', a);
            assert(o.per_dout == 18);
            for k = 1:3
                o = b.tick('per_en', true, 'per_addr', a+1);
                assert(o.per_dout == 32768);
            end
            assert(b.rx_level == 1 && b.read(0) == bitor(b.DATA_VALID, uint32(52)));
            b.tick('per_en', true, 'per_addr', a+2, 'per_we', 3, 'per_din', 1);
            assert(~isempty(b.last_error));
            b.tick('puc_rst', true);
            assert(b.read(8) == 3);
            fprintf('peripheral_uart_bb: loopback, read side effects, decode and reset passed.\n');
        end
    end
end
