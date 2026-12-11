% AHB4 UART bus adapter and self-test.
classdef peripheral_uart_ahb4 < peripheral_design

    properties (Constant)
        HADDR_WIDTH = 32;
        HDATA_WIDTH = 32;
        IDLE = 0;
        BUSY = 1;
        NONSEQ = 2;
        SEQ = 3;
        OKAY = 0;
        ERROR = 1;
        SINGLE = 0;
        INCR = 1;
        WRAP4 = 2;
        INCR4 = 3;
        WRAP8 = 4;
        INCR8 = 5;
        WRAP16 = 6;
        INCR16 = 7;
    end

    properties (SetAccess = private)
        wait_states
    end

    properties (Access = private)
        pending = []
        error_phase = false
    end

    methods
        % Initialize the UART and the AHB4 interface state.
        function obj = peripheral_uart_ahb4(config, base_addr, wait_states)
            if nargin < 1
                config = struct();
            end
            if nargin < 2
                base_addr = 0;
            end
            if nargin < 3
                wait_states = 0;
            end
            obj@peripheral_design(config, base_addr);
            obj.wait_states = obj.wait_count(wait_states);
        end

        % Advance the pipelined address and data phases, including wait states and the two-cycle ERROR response.
        function o = tick(obj, varargin)
            % Empty HREADY models a single slave tied to its own HREADYOUT.
            s = obj.inputs(struct('hsel', false, 'haddr', 0, 'htrans', 0, 'hwrite', false, 'hsize', 2, ...
                'hburst', 0, 'hprot', 0, 'hmastlock', false, 'hwdata', 0, 'hready', [], ...
                'hresetn', true, 'rx', 1), varargin{:});
            if ~s.hresetn
                obj.pending = [];
                obj.error_phase = false;
                obj.reset_core();
            end
            o = struct('hreadyout', true, 'hresp', obj.OKAY, 'hrdata', uint32(0), 'tx', obj.tx, 'irq', obj.irq);
            if ~s.hresetn
                return;
            end
            global_ready = isempty(s.hready) || logical(s.hready);
            if ~isempty(obj.pending)
                p = obj.pending;
                if obj.error_phase
                    o.hresp = obj.ERROR;
                elseif p.wait > 0
                    o.hreadyout = false;
                    obj.pending.wait = p.wait-1;
                else
                    try
                        m = obj.lanes(p.addr, p.size);
                        obj.decode(p.addr);
                        if p.write
                            if global_ready
                                obj.write_word(p.addr, s.hwdata, m);
                            end
                        else
                            o.hrdata = obj.peek_word(p.addr, m);
                            if global_ready
                                obj.read_word(p.addr, m);
                            end
                        end
                    catch exc
                        if ~obj.is_bus_error(exc)
                            rethrow(exc);
                        end
                        % First ERROR cycle stalls; second ERROR cycle terminates.
                        o.hreadyout = false;
                        o.hresp = obj.ERROR;
                        obj.error_phase = true;
                    end
                end
            end
            if o.hreadyout && global_ready
                obj.pending = [];
                obj.error_phase = false;
                if s.hsel && any(s.htrans == [obj.NONSEQ obj.SEQ])
                    obj.pending = struct('addr', s.haddr, 'size', s.hsize, 'write', s.hwrite, 'wait', obj.wait_states);
                end
            end
            tick@peripheral_design(obj, s.rx);
        end

        % Issue an address phase and drive the data phase until HREADYOUT completes the transfer.
        function o = transfer(obj, offset, data, size_code)
            if nargin < 3
                data = [];
            end
            if nargin < 4
                size_code = 2;
            end
            w = ~isempty(data);
            if ~w
                data = 0;
            end
            obj.tick('hsel', true, 'htrans', obj.NONSEQ, 'haddr', obj.base_addr+offset, 'hwrite', w, 'hsize', size_code);
            for k = 1:obj.wait_states+2
                o = obj.tick('hwdata', data);
                if o.hreadyout
                    return;
                end
            end
            error('UART:Timeout', 'AHB transfer did not complete');
        end

        % Write a UART register through the bus adapter.
        function write(obj, offset, data)
            o = obj.transfer(offset, data);
            assert(o.hresp == obj.OKAY, 'UART:Access', 'AHB write failed');
        end

        % Read a UART register through the bus adapter.
        function data = read(obj, offset)
            o = obj.transfer(offset);
            assert(o.hresp == obj.OKAY, 'UART:Access', 'AHB read failed');
            data = o.hrdata;
        end
    end

    methods (Static)
        % Verify bus writes, serial loopback, RX FIFO reads, and interrupt clearing.
        % Exercise narrow accesses, wait states, error responses, and reset.
        function self_test()
            b = peripheral_uart_ahb4(struct('clock_hz', 1000000, 'baud_rate', 100000), 256, 2);
            b.bus_loopback_check(b, @(a, d)b.write(a, d), @(a)b.read(a));
            o = b.transfer(8, 7, 0);
            assert(o.hresp == b.OKAY && b.read(8) == 7);
            o = b.transfer(4, 1);
            assert(o.hresp == b.ERROR);
            b.tick('hresetn', false);
            assert(b.read(8) == 3);
            fprintf('peripheral_uart_ahb4: loopback, narrow access, wait states and error passed.\n');
        end
    end
end
