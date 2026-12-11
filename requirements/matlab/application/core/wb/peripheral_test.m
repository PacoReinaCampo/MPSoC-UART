% Wishbone UART bus adapter and self-test.
classdef peripheral_uart_wb < peripheral_design

    properties (Constant)
        ADR_WIDTH = 32;
        DAT_WIDTH = 32;
        SEL_WIDTH = 4;
        CLASSIC = 0;
    end

    properties (SetAccess = private)
        wait_states
        word_addressed
    end

    properties (Access = private)
        pending = []
    end

    methods
        % Initialize the UART and the Wishbone interface state.
        function obj = peripheral_uart_wb(config, base_addr, wait_states, word_addressed)
            if nargin < 1
                config = struct();
            end
            if nargin < 2
                base_addr = 0;
            end
            if nargin < 3
                wait_states = 0;
            end
            if nargin < 4
                word_addressed = false;
            end
            obj@peripheral_design(config, base_addr);
            obj.wait_states = obj.wait_count(wait_states);
            obj.word_addressed = logical(word_addressed);
        end

        % Track the Classic cycle through wait states and terminate with ACK or ERR.
        function out = tick(obj, varargin)
            s = obj.inputs(struct('cyc_i', false, 'stb_i', false, 'we_i', false, 'adr_i', 0, ...
                'dat_i', 0, 'sel_i', 15, 'rst_i', false, 'rx', 1), varargin{:});
            if s.rst_i
                obj.pending = [];
                obj.reset_core();
            end
            out = struct('ack_o', false, 'err_o', false, 'dat_o', uint32(0), 'tx', obj.tx, 'irq', obj.irq);
            if s.rst_i
                return;
            end
            request = [double(s.adr_i) double(s.we_i) double(s.dat_i) double(s.sel_i)];
            if ~(s.cyc_i && s.stb_i)
                obj.pending = [];
            elseif isempty(obj.pending)
                obj.pending = struct('request', request, 'wait', obj.wait_states);
            elseif obj.pending.wait > 0
                obj.pending.wait = obj.pending.wait-1;
            else
                try
                    assert(isequal(request, obj.pending.request), 'UART:Access', 'Wishbone controls changed');
                    a = double(s.adr_i)*(1+3*obj.word_addressed);
                    obj.lanes(a, 2);
                    obj.byte_mask(s.sel_i);
                    if s.we_i
                        obj.write_word(a, s.dat_i, s.sel_i);
                    elseif s.sel_i ~= 0
                        out.dat_o = obj.read_word(a, s.sel_i);
                    else
                        obj.decode(a);
                    end
                    out.ack_o = true;
                catch exc
                    if ~obj.is_bus_error(exc)
                        rethrow(exc);
                    end
                    out.err_o = true;
                end
                obj.pending = [];
            end
            tick@peripheral_design(obj, s.rx);
        end

        % Hold CYC and STB with stable request signals until ACK or ERR.
        function o = transfer(obj, offset, data, sel)
            if nargin < 3
                data = [];
            end
            if nargin < 4
                sel = 15;
            end
            w = ~isempty(data);
            if ~w
                data = 0;
            end
            s = struct('cyc_i', true, 'stb_i', true, 'we_i', w, 'adr_i', ...
                (obj.base_addr+offset)/(1+3*obj.word_addressed), 'dat_i', data, 'sel_i', sel);
            for k = 1:obj.wait_states+2
                o = obj.tick(s);
                if o.ack_o || o.err_o
                    return;
                end
            end
            error('UART:Timeout', 'Wishbone transfer did not complete');
        end

        % Write a UART register through the bus adapter.
        function write(obj, offset, data)
            o = obj.transfer(offset, data);
            assert(o.ack_o && ~o.err_o, 'UART:Access', 'Wishbone write failed');
        end

        % Read a UART register through the bus adapter.
        function data = read(obj, offset)
            o = obj.transfer(offset);
            assert(o.ack_o && ~o.err_o, 'UART:Access', 'Wishbone read failed');
            data = o.dat_o;
        end
    end

    methods (Static)
        % Verify bus writes, serial loopback, RX FIFO reads, and interrupt clearing.
        % Exercise byte selects, word addressing, error termination, and reset.
        function self_test()
            b = peripheral_uart_wb(struct('clock_hz', 1000000, 'baud_rate', 100000), 256, 1, true);
            b.bus_loopback_check(b, @(a, d)b.write(a, d), @(a)b.read(a));
            o = b.transfer(4, 1);
            assert(o.err_o && ~o.ack_o);
            o = b.transfer(8, 7, 1);
            assert(o.ack_o && b.read(8) == 7);
            b.tick('rst_i', true);
            assert(b.read(8) == 3);
            fprintf('peripheral_uart_wb: loopback, word addressing, wait states and reset passed.\n');
        end
    end
end
