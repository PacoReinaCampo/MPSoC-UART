% TileLink UL UART bus adapter and self-test.
classdef peripheral_uart_tl < peripheral_design

    properties (Constant)
        ADDRESS_BITS = 32;
        DATA_BITS = 32;
        MASK_BITS = 4;
        PUT_FULL_DATA = 0;
        PUT_PARTIAL_DATA = 1;
        GET = 4;
        ACCESS_ACK = 0;
        ACCESS_ACK_DATA = 1;
    end

    properties (SetAccess = private)
        source_width
    end

    properties (Access = private)
        response = []
    end

    methods
        % Initialize the UART and the TileLink UL interface state.
        function obj = peripheral_uart_tl(config, base_addr, source_width)
            if nargin < 1
                config = struct();
            end
            if nargin < 2
                base_addr = 0;
            end
            if nargin < 3
                source_width = 4;
            end
            obj@peripheral_design(config, base_addr);
            validateattributes(source_width, {'numeric'}, {'scalar', 'integer', '>=', 1, '<=', 32});
            obj.source_width = source_width;
        end

        % Validate an A-channel request and keep the D-channel response stable until accepted.
        function o = tick(obj, varargin)
            s = obj.inputs(struct('a_valid', false, 'a_opcode', 4, 'a_param', 0, 'a_size', 2, ...
                'a_source', 0, 'a_address', 0, 'a_mask', 15, 'a_data', 0, 'a_corrupt', false, ...
                'd_ready', false, 'reset', false, 'rx', 1), varargin{:});
            if s.reset
                obj.response = [];
                obj.reset_core();
            end
            o = struct('a_ready', ~s.reset && isempty(obj.response), 'd_valid', ~isempty(obj.response), ...
                'd_opcode', 0, 'd_param', 0, 'd_size', 0, 'd_source', 0, 'd_sink', 0, ...
                'd_denied', false, 'd_data', uint32(0), 'd_corrupt', false, 'tx', obj.tx, 'irq', obj.irq);
            if ~isempty(obj.response)
                names = fieldnames(obj.response);
                for k = 1:numel(names)
                    n = names{k};
                    o.(n) = obj.response.(n);
                end
            end
            if s.reset
                return;
            end
            if o.d_valid && s.d_ready
                obj.response = [];
            end
            if s.a_valid && o.a_ready
                d = uint32(0);
                denied = false;
                get = s.a_opcode == obj.GET;
                try
                    m = obj.lanes(s.a_address, s.a_size);
                    obj.byte_mask(s.a_mask);
                    assert(s.a_param == 0 && ~s.a_corrupt && s.a_source >= 0 && ...
                        s.a_source<2^obj.source_width && s.a_source == floor(s.a_source), ...
                        'UART:Access', 'Invalid TileLink request');
                    if any(s.a_opcode == [obj.GET obj.PUT_FULL_DATA])
                        assert(s.a_mask == m, 'UART:Access', 'Invalid full-transfer mask');
                    elseif s.a_opcode == obj.PUT_PARTIAL_DATA
                        assert(bitand(uint32(s.a_mask), bitcmp(m)) == 0, 'UART:Access', 'Partial mask outside transfer lanes');
                    else
                        error('UART:Access', 'Unsupported TL-UL opcode');
                    end
                    if get
                        d = obj.read_word(s.a_address, m);
                    else
                        obj.write_word(s.a_address, s.a_data, s.a_mask);
                    end
                catch exc
                    if ~obj.is_bus_error(exc)
                        rethrow(exc);
                    end
                    denied = true;
                end
                % Hold D payload until the receiver accepts it.
                obj.response = struct('d_opcode', double(get), 'd_size', s.a_size, 'd_source', s.a_source, ...
                    'd_denied', denied, 'd_data', d, 'd_corrupt', denied && get);
            end
            tick@peripheral_design(obj, s.rx);
        end

        % Send a request on A and collect its response on D.
        function o = transfer(obj, offset, data, opcode, size_code, mask)
            if nargin < 3
                data = [];
            end
            if nargin < 4
                opcode = obj.PUT_FULL_DATA;
                if isempty(data)
                    opcode = obj.GET;
                end
            end
            if nargin < 5
                size_code = 2;
            end
            if nargin < 6
                mask = 15;
            end
            if isempty(data)
                data = 0;
            end
            r = obj.tick('a_valid', true, 'a_address', obj.base_addr+offset, 'a_data', data, ...
                'a_opcode', opcode, 'a_size', size_code, 'a_mask', mask);
            assert(r.a_ready, 'UART:Busy', 'TileLink request not accepted');
            o = obj.tick('d_ready', true);
            assert(o.d_valid, 'UART:Timeout', 'Missing TileLink response');
        end

        % Write a UART register through the bus adapter.
        function write(obj, offset, data)
            o = obj.transfer(offset, data);
            assert(~o.d_denied, 'UART:Access', 'TileLink write failed');
        end

        % Read a UART register through the bus adapter.
        function data = read(obj, offset)
            o = obj.transfer(offset);
            assert(~o.d_denied, 'UART:Access', 'TileLink read failed');
            data = o.d_data;
        end
    end

    methods (Static)
        % Verify bus writes, serial loopback, RX FIFO reads, and interrupt clearing.
        % Exercise request masks, denied accesses, source IDs, and response backpressure.
        function self_test()
            b = peripheral_uart_tl(struct('clock_hz', 1000000, 'baud_rate', 100000), 256);
            b.bus_loopback_check(b, @(a, d)b.write(a, d), @(a)b.read(a));
            o = b.transfer(4, 1);
            assert(o.d_denied);
            o = b.transfer(8, 7, b.PUT_PARTIAL_DATA, 2, 1);
            assert(~o.d_denied && b.read(8) == 7);
            b.tick('a_valid', true, 'a_address', 264, 'a_source', 11);
            a = b.tick();
            c = b.tick('a_valid', true);
            assert(a.d_valid && ~a.a_ready && a.d_source == 11 && isequal(a, c));
            b.tick('d_ready', true);
            b.tick('reset', true);
            assert(b.read(8) == 3);
            fprintf('peripheral_uart_tl: loopback, mask, denial and backpressure passed.\n');
        end
    end
end
