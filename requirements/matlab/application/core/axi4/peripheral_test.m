% AXI4 UART bus adapter and self-test.
classdef peripheral_uart_axi4 < peripheral_design

    properties (Constant)
        AXI_ADDR_WIDTH = 32;
        AXI_DATA_WIDTH = 32;
        AXI_STRB_WIDTH = 4;
        OKAY = 0;
        EXOKAY = 1;
        SLVERR = 2;
        DECERR = 3;
        FIXED = 0;
        INCR = 1;
        WRAP = 2;
    end

    properties (SetAccess = private)
        id_width
    end

    properties (Access = private)
        aw = [];
        ar = [];
        w = [];
        b = [];
        r = [];
    end

    methods
        % Initialize the UART and the AXI4 interface state.
        function obj = peripheral_uart_axi4(config, base_addr, id_width)
            if nargin < 1
                config = struct();
            end
            if nargin < 2
                base_addr = 0;
            end
            if nargin < 3
                id_width = 4;
            end
            obj@peripheral_design(config, base_addr);
            validateattributes(id_width, {'numeric'}, {'scalar', 'integer', '>=', 1, '<=', 32});
            obj.id_width = id_width;
        end

        % Buffer independent address and data handshakes and hold B and R responses under backpressure.
        function o = tick(obj, varargin)
            s = obj.inputs(struct('awvalid', false, 'awaddr', 0, 'awlen', 0, 'awsize', 2, ...
                'awburst', 1, 'awid', 0, 'awlock', 0, 'awcache', 0, 'awprot', 0, 'awqos', 0, 'awregion', 0, ...
                'wvalid', false, 'wdata', 0, 'wstrb', 15, 'wlast', true, 'bready', false, ...
                'arvalid', false, 'araddr', 0, 'arlen', 0, 'arsize', 2, 'arburst', 1, 'arid', 0, 'arlock', 0, ...
                'arcache', 0, 'arprot', 0, 'arqos', 0, 'arregion', 0, 'rready', false, 'aresetn', true, 'rx', 1), varargin{:});
            if ~s.aresetn
                obj.clear_channels();
                obj.reset_core();
            end
            o = struct('awready', s.aresetn && isempty(obj.aw) && isempty(obj.b), ...
                'wready', s.aresetn && isempty(obj.w) && isempty(obj.b), ...
                'arready', s.aresetn && isempty(obj.ar) && isempty(obj.r), ...
                'bvalid', ~isempty(obj.b), 'bid', 0, 'bresp', obj.OKAY, 'rvalid', ~isempty(obj.r), ...
                'rid', 0, 'rdata', uint32(0), 'rresp', obj.OKAY, 'rlast', false, 'tx', obj.tx, 'irq', obj.irq);
            if o.bvalid
                o.bid = obj.b.ident;
                o.bresp = obj.b.resp;
            end
            if o.rvalid
                o.rid = obj.r.ident;
                o.rdata = obj.r.data;
                o.rresp = obj.r.resp;
                o.rlast = obj.r.last;
            end
            if ~s.aresetn
                return;
            end
            if o.bvalid && s.bready
                obj.b = [];
            end
            if o.rvalid && s.rready
                if obj.r.last
                    obj.ar = [];
                end
                obj.r = [];
            end
            if s.awvalid && o.awready
                obj.aw = obj.burst(s.awaddr, s.awlen, s.awsize, s.awburst, s.awid, s.awlock);
            end
            if s.arvalid && o.arready
                obj.ar = obj.burst(s.araddr, s.arlen, s.arsize, s.arburst, s.arid, s.arlock);
            end
            if s.wvalid && o.wready
                obj.w = struct('data', s.wdata, 'strobe', s.wstrb, 'last', logical(s.wlast));
            end
            % Buffer W independently so write data may precede its address.
            if ~isempty(obj.aw) && ~isempty(obj.w)
                t = obj.aw;
                w = obj.w;
                expected = t.index == t.count;
                if w.last ~= expected
                    t.resp = max(t.resp, obj.SLVERR);
                elseif ~isempty(t.addresses)
                    a = t.addresses(t.index);
                    try
                        obj.byte_mask(w.strobe);
                        assert(bitand(uint32(w.strobe), bitcmp(obj.lanes(a, t.size))) == 0, ...
                            'UART:Access', 'Strobe outside transfer lanes');
                        obj.write_word(a, w.data, w.strobe);
                    catch exc
                        if ~obj.is_bus_error(exc)
                            rethrow(exc);
                        end
                        t.resp = max(t.resp, obj.error_response(exc));
                    end
                end
                obj.w = [];
                t.index = t.index+1;
                obj.aw = t;
                if expected || w.last
                    obj.b = struct('ident', t.ident, 'resp', t.resp);
                    obj.aw = [];
                end
            end
            if ~isempty(obj.ar) && isempty(obj.r)
                t = obj.ar;
                d = uint32(0);
                resp = t.resp;
                if ~isempty(t.addresses)
                    a = t.addresses(t.index);
                    try
                        d = obj.read_word(a, obj.lanes(a, t.size));
                    catch exc
                        if ~obj.is_bus_error(exc)
                            rethrow(exc);
                        end
                        resp = obj.error_response(exc);
                    end
                end
                obj.r = struct('ident', t.ident, 'data', d, 'resp', resp, 'last', t.index == t.count);
                t.index = t.index+1;
                obj.ar = t;
            end
            tick@peripheral_design(obj, s.rx);
        end

        % Send one AW/W request pair and collect the B response.
        function o = write_transfer(obj, offset, data, strobe, size_code)
            if nargin < 4
                strobe = 15;
            end
            if nargin < 5
                size_code = 2;
            end
            o = obj.tick('awvalid', true, 'awaddr', obj.base_addr+offset, 'awsize', size_code, ...
                'wvalid', true, 'wdata', data, 'wstrb', strobe);
            assert(o.awready && o.wready, 'UART:Busy', 'AXI write request not accepted');
            o = obj.tick('bready', true);
            assert(o.bvalid, 'UART:Timeout', 'Missing AXI write response');
        end

        % Send one AR request and collect the R response.
        function o = read_transfer(obj, offset, size_code)
            if nargin < 3
                size_code = 2;
            end
            o = obj.tick('arvalid', true, 'araddr', obj.base_addr+offset, 'arsize', size_code);
            assert(o.arready, 'UART:Busy', 'AXI read request not accepted');
            o = obj.tick('rready', true);
            assert(o.rvalid && o.rlast, 'UART:Timeout', 'Missing AXI read response');
        end

        % Write a UART register through the bus adapter.
        function write(obj, offset, data)
            o = obj.write_transfer(offset, data);
            assert(o.bresp == obj.OKAY, 'UART:Access', 'AXI write failed');
        end

        % Read a UART register through the bus adapter.
        function data = read(obj, offset)
            o = obj.read_transfer(offset);
            assert(o.rresp == obj.OKAY, 'UART:Access', 'AXI read failed');
            data = o.rdata;
        end
    end

    methods (Access = private)
        % Discard outstanding AXI4 channel state on reset.
        function clear_channels(obj)
            obj.aw = [];
            obj.ar = [];
            obj.w = [];
            obj.b = [];
            obj.r = [];
        end

        % Validate the burst and compute beat addresses without crossing a 4 KiB boundary.
        function t = burst(obj, address, len, size_code, kind, ident, lock)
            a = double(address);
            n = double(len)+1;
            z = double(size_code);
            assert(isscalar(n) && isfinite(n) && n == floor(n) && n >= 1 && n <= 256, ...
                'UART:Input', 'AXLEN must be an unsigned 8-bit value');
            valid = any(z == [0 1 2]) && a >= 0 && a <= 4294967295 && a == floor(a) && ...
                mod(a, 2^z) == 0 && any(kind == [obj.FIXED obj.INCR obj.WRAP]) && ~lock && ...
                (kind ~= obj.FIXED || n <= 16) && (kind ~= obj.WRAP || any(n == [2 4 8 16])) && ...
                ident >= 0 && ident<2^obj.id_width && ident == floor(ident);
            addresses = [];
            if valid
                step = 2^z;
                boundary = floor(a/(n*step))*(n*step);
                if kind == obj.FIXED
                    addresses = repmat(a, 1, n);
                else
                    addresses = a+(0:n-1)*step;
                end
                if kind == obj.WRAP
                    addresses = boundary+mod(addresses-boundary, n*step);
                end
                valid = all(floor(addresses/4096) == floor(a/4096)) && ...
                    all(floor((addresses+step-1)/4096) == floor(a/4096)) && all(addresses+step-1 <= 4294967295);
            end
            resp = obj.OKAY;
            if ~valid
                addresses = [];
                resp = obj.SLVERR;
            end
            t = struct('addresses', addresses, 'count', n, 'index', 1, 'size', z, 'ident', ident, 'resp', resp);
        end

        % Translate an address decode or register access failure to an AXI4 response.
        function r = error_response(obj, exc)
            r = obj.SLVERR;
            if strcmp(exc.identifier, 'UART:Decode')
                r = obj.DECERR;
            end
        end
    end

    methods (Static)
        % Verify bus writes, serial loopback, RX FIFO reads, and interrupt clearing.
        % Exercise independent channels, response stalls, bursts, access errors, and reset.
        function self_test()
            b = peripheral_uart_axi4(struct('clock_hz', 1000000, 'baud_rate', 100000), 256);
            b.bus_loopback_check(b, @(a, d)b.write(a, d), @(a)b.read(a));
            o = b.write_transfer(4, 1);
            assert(o.bresp == b.SLVERR);
            o = b.read_transfer(256);
            assert(o.rresp == b.DECERR);
            b.tick('wvalid', true, 'wdata', 7, 'wstrb', 1);
            o = b.tick('awvalid', true, 'awaddr', 264, 'awid', 9);
            assert(o.awready && ~o.wready);
            o = b.tick();
            assert(o.bvalid && o.bid == 9 && o.bresp == b.OKAY);
            o = b.tick('bready', true);
            assert(o.bvalid && o.bid == 9);
            assert(b.read(8) == 7);
            % A two-beat FIXED burst targets the FIFO port twice.
            b.tick('awvalid', true, 'awaddr', 256, 'awlen', 1, 'awburst', b.FIXED, ...
                'wvalid', true, 'wdata', 17, 'wlast', false);
            b.tick('wvalid', true, 'wdata', 34, 'wlast', true);
            o = b.tick('bready', true);
            assert(o.bvalid && o.bresp == b.OKAY);
            for k = 1:b.transfer_cycles(2)
                b.tick();
            end
            b.tick('arvalid', true, 'araddr', 256, 'arlen', 1, 'arburst', b.FIXED, 'arid', 5);
            a = b.tick();
            o = b.tick('rready', true);
            assert(a.rdata == o.rdata && a.rid == 5 && ~o.rlast);
            o = b.tick('rready', true);
            assert(o.rlast && o.rdata == bitor(b.DATA_VALID, uint32(34)));
            b.tick('aresetn', false);
            assert(b.read(8) == 3);
            fprintf('peripheral_uart_axi4: loopback, channels, bursts, errors and reset passed.\n');
        end
    end
end
