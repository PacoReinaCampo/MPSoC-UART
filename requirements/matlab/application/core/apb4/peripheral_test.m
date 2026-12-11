% APB4 UART bus adapter and self-test.
classdef peripheral_uart_apb4 < peripheral_design

    properties (Constant)
        PADDR_WIDTH = 32;
        PDATA_WIDTH = 32;
        PSTRB_WIDTH = 4;
        PPROT_WIDTH = 3;
    end

    properties (SetAccess = private)
        wait_states
    end

    properties (Access = private)
        pending = []
    end

    methods
        % Initialize the UART and the APB4 interface state.
        function obj = peripheral_uart_apb4(config, base_addr, wait_states)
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

        % Latch SETUP controls and complete the register access in ACCESS after any configured wait states.
        function out = tick(obj, varargin)
            s = obj.inputs(struct('psel', false, 'penable', false, 'paddr', 0, 'pwrite', false, ...
                'pwdata', 0, 'pstrb', 0, 'pprot', 0, 'presetn', true, 'rx', 1), varargin{:});
            if ~s.presetn
                obj.pending = [];
                obj.reset_core();
            end
            out = struct('pready', false, 'prdata', uint32(0), 'pslverr', false, 'tx', obj.tx, 'irq', obj.irq);
            if ~s.presetn
                return;
            end
            request = [double(s.paddr) double(s.pwrite) double(s.pwdata) double(s.pstrb) double(s.pprot)];
            if ~s.psel
                obj.pending = [];
            elseif ~s.penable
                % Capture setup phase; complete only in an access phase.
                obj.pending = struct('request', request, 'wait', obj.wait_states);
            elseif ~isempty(obj.pending)
                if obj.pending.wait > 0
                    obj.pending.wait = obj.pending.wait-1;
                else
                    out.pready = true;
                    try
                        assert(isequal(request, obj.pending.request), 'UART:Access', 'APB controls changed');
                        obj.lanes(s.paddr, 2);
                        if s.pwrite
                            obj.write_word(s.paddr, s.pwdata, s.pstrb);
                        else
                            assert(s.pstrb == 0, 'UART:Access', 'PSTRB must be zero for reads');
                            out.prdata = obj.read_word(s.paddr);
                        end
                    catch exc
                        if ~obj.is_bus_error(exc)
                            rethrow(exc);
                        end
                        out.pslverr = true;
                    end
                    obj.pending = [];
                end
            end
            tick@peripheral_design(obj, s.rx);
        end

        % Drive SETUP, then hold the ACCESS controls until PREADY is asserted.
        function out = transfer(obj, offset, data, strobe)
            if nargin < 3
                data = [];
            end
            if nargin < 4
                strobe = 15*~isempty(data);
            end
            w = ~isempty(data);
            if ~w
                data = 0;
            end
            s = struct('psel', true, 'penable', false, 'paddr', obj.base_addr+offset, ...
                'pwrite', w, 'pwdata', data, 'pstrb', strobe);
            obj.tick(s);
            s.penable = true;
            for k = 1:obj.wait_states+1
                out = obj.tick(s);
                if out.pready
                    return;
                end
            end
            error('UART:Timeout', 'APB transfer did not complete');
        end

        % Write a UART register through the bus adapter.
        function write(obj, offset, data)
            o = obj.transfer(offset, data);
            assert(~o.pslverr, 'UART:Access', 'APB write failed');
        end

        % Read a UART register through the bus adapter.
        function data = read(obj, offset)
            o = obj.transfer(offset);
            assert(~o.pslverr, 'UART:Access', 'APB read failed');
            data = o.prdata;
        end
    end

    methods (Static)
        % Verify bus writes, serial loopback, RX FIFO reads, and interrupt clearing.
        % Exercise byte strobes, wait states, access errors, and reset.
        function self_test()
            b = peripheral_uart_apb4(struct('clock_hz', 1000000, 'baud_rate', 100000), 256, 2);
            b.bus_loopback_check(b, @(a, d)b.write(a, d), @(a)b.read(a));
            o = b.transfer(4, 1);
            assert(o.pslverr);
            o = b.transfer(8, 7, 1);
            assert(~o.pslverr && b.read(8) == 7);
            b.tick('presetn', false);
            assert(b.read(8) == 3);
            fprintf('peripheral_uart_apb4: loopback, wait states, strobes and reset passed.\n');
        end
    end
end
