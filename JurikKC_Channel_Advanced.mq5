//+------------------------------------------------------------------+
//|                                        JurikKC_Channel_Advanced.mq5 |
//|         Jurik 肯特纳通道 + 分层止盈 + 追踪止损 + 内部文字信号   |
//+------------------------------------------------------------------+
#property copyright "Copyright 2024"
#property link      ""
#property version   "2.00"
#property indicator_chart_window
#property indicator_buffers 6
#property indicator_plots   4

//--- 绘制中轨（灰色线）
#property indicator_label1  "Middle"
#property indicator_type1   DRAW_LINE
#property indicator_color1  clrGray
#property indicator_style1  STYLE_SOLID
#property indicator_width1  1

//--- 绘制上轨（蓝色虚线）
#property indicator_label2  "Upper"
#property indicator_type2   DRAW_LINE
#property indicator_color2  clrDodgerBlue
#property indicator_style2  STYLE_DASH
#property indicator_width2  1

//--- 绘制下轨（蓝色虚线）
#property indicator_label3  "Lower"
#property indicator_type3   DRAW_LINE
#property indicator_color3  clrDodgerBlue
#property indicator_style3  STYLE_DASH
#property indicator_width3  1

//--- 填色缓冲区（上轨与下轨之间）
#property indicator_label4  "Fill"
#property indicator_type4   DRAW_FILLING
#property indicator_color4  clrGreen, clrRed

//--- 追踪止损线
#property indicator_label5  "TrailingStop"
#property indicator_type5   DRAW_LINE
#property indicator_color5  clrOrange
#property indicator_style5  STYLE_DOT
#property indicator_width5  1

//--- 分层止盈线
#property indicator_label6  "TakeProfit"
#property indicator_type6   DRAW_LINE
#property indicator_color6  clrLimeGreen
#property indicator_style6  STYLE_DOT
#property indicator_width6  1

//--- 输入参数 - 基础参数
input int    JMAPeriod      = 10;          // JMA周期
input double KCMultiplier   = 1.8;         // 通道倍数
input int    ATRPeriod      = 10;          // ATR周期
input int    FontSize       = 18;          // 信号文字大小

//--- 输入参数 - 止损和止盈
input double TrailingStopPercent = 0.5;    // 追踪止损 (倍数ATR的%)
input double TP1Percent          = 0.3;    // 第一层止盈 (倍数ATR的%)
input double TP2Percent          = 0.6;    // 第二层止盈 (倍数ATR的%)
input double TP3Percent          = 1.0;    // 第三层止盈 (倍数ATR的%)
input bool   UseTrailingStop     = true;   // 启用追踪止损
input bool   UseLayeredTP        = true;   // 启用分层止盈

//--- 颜色配置
input color  BuyColor       = clrLime;
input color  SellColor      = clrRed;
input color  CloseBuyColor  = clrYellow;
input color  CloseSellColor = clrOrange;
input bool   ShowSignalText = true;

//--- 缓冲区
double MiddleBuffer[];
double UpperBuffer[];
double LowerBuffer[];
double FillBuffer[];
double TrailingStopBuffer[];
double TakeProfitBuffer[];

//--- 指标句柄
int maHandle;
int atrHandle;

//--- 全局变量
string objPrefix = "JurikKC_";
int    lastSignal = 0;                // 0=空闲, 1=多头, -1=空头
datetime lastSignalTime = 0;
string labelName = "JurikKC_Status";

// 追踪止损状态
double entryPrice = 0;                // 入场价格
double highestPrice = 0;              // 最高价格（多头）
double lowestPrice = 0;               // 最低价格（空头）
double currentTrailingStop = 0;       // 当前追踪止损
double currentTakeProfit = 0;         // 当前止盈

// 分层止盈状态
bool tp1Hit = false;                  // 第一层止盈是否触发
bool tp2Hit = false;                  // 第二层止盈是否触发
bool tp3Hit = false;                  // 第三层止盈是否触发

//+------------------------------------------------------------------+
//| 初始化                                                           |
//+------------------------------------------------------------------+
int OnInit()
{
   SetIndexBuffer(0, MiddleBuffer, INDICATOR_DATA);
   SetIndexBuffer(1, UpperBuffer, INDICATOR_DATA);
   SetIndexBuffer(2, LowerBuffer, INDICATOR_DATA);
   SetIndexBuffer(3, FillBuffer, INDICATOR_DATA);
   SetIndexBuffer(4, TrailingStopBuffer, INDICATOR_DATA);
   SetIndexBuffer(5, TakeProfitBuffer, INDICATOR_DATA);
   
   IndicatorSetString(INDICATOR_SHORTNAME, "Jurik KC Channel Advanced");
   PlotIndexSetInteger(3, PLOT_DRAW_TYPE, DRAW_FILLING);
   PlotIndexSetInteger(3, PLOT_LINE_COLOR, 0, clrGreen);
   PlotIndexSetInteger(3, PLOT_LINE_COLOR, 1, clrRed);
   
   // 创建指标句柄（EMA作为JMA替代）
   maHandle = iMA(_Symbol, PERIOD_CURRENT, JMAPeriod, 0, MODE_EMA, PRICE_CLOSE);
   atrHandle = iATR(_Symbol, PERIOD_CURRENT, ATRPeriod);
   if(maHandle == INVALID_HANDLE || atrHandle == INVALID_HANDLE) {
      Print("指标句柄创建失败");
      return(INIT_FAILED);
   }
   
   // 左上角状态标签
   if(ObjectFind(0, labelName) < 0) {
      ObjectCreate(0, labelName, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, labelName, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, labelName, OBJPROP_XDISTANCE, 10);
      ObjectSetInteger(0, labelName, OBJPROP_YDISTANCE, 30);
      ObjectSetInteger(0, labelName, OBJPROP_FONTSIZE, FontSize+4);
      ObjectSetInteger(0, labelName, OBJPROP_COLOR, clrWhite);
      ObjectSetString(0, labelName, OBJPROP_FONT, "Arial Bold");
      ObjectSetString(0, labelName, OBJPROP_TEXT, "等待信号");
   }
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| 反初始化                                                         |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   IndicatorRelease(maHandle);
   IndicatorRelease(atrHandle);
   ObjectsDeleteAll(0, objPrefix);
   ObjectDelete(0, labelName);
}

//+------------------------------------------------------------------+
//| 更新追踪止损（多头）                                             |
//+------------------------------------------------------------------+
void UpdateTrailingStopLong(double price, double atr, double atrMultiplier)
{
   if(lastSignal != 1) return;  // 只在多头时更新
   
   if(!UseTrailingStop) {
      currentTrailingStop = entryPrice - atr * atrMultiplier;
      return;
   }
   
   // 追踪止损点：以最高价下方追踪
   double newStop = highestPrice - atr * atrMultiplier * (TrailingStopPercent / 100.0);
   
   // 只允许止损上移，不允许下移（保护利润）
   if(newStop > currentTrailingStop) {
      currentTrailingStop = newStop;
      highestPrice = price;
   }
   
   // 更新最高价
   if(price > highestPrice) {
      highestPrice = price;
   }
}

//+------------------------------------------------------------------+
//| 更新追踪止损（空头）                                             |
//+------------------------------------------------------------------+
void UpdateTrailingStopShort(double price, double atr, double atrMultiplier)
{
   if(lastSignal != -1) return;  // 只在空头时更新
   
   if(!UseTrailingStop) {
      currentTrailingStop = entryPrice + atr * atrMultiplier;
      return;
   }
   
   // 追踪止损点：以最低价上方追踪
   double newStop = lowestPrice + atr * atrMultiplier * (TrailingStopPercent / 100.0);
   
   // 只允许止损下移，不允许上移（保护利润）
   if(newStop < currentTrailingStop) {
      currentTrailingStop = newStop;
      lowestPrice = price;
   }
   
   // 更新最低价
   if(price < lowestPrice) {
      lowestPrice = price;
   }
}

//+------------------------------------------------------------------+
//| 计算分层止盈（多头）                                             |
//+------------------------------------------------------------------+
string CheckLayeredTakeProfitLong(double price, double atr, double atrMultiplier)
{
   if(lastSignal != 1 || !UseLayeredTP) return "";
   
   double tp1 = entryPrice + atr * atrMultiplier * (TP1Percent / 100.0);
   double tp2 = entryPrice + atr * atrMultiplier * (TP2Percent / 100.0);
   double tp3 = entryPrice + atr * atrMultiplier * (TP3Percent / 100.0);
   
   string signal = "";
   color clr = BuyColor;
   
   // 检查三层止盈
   if(price >= tp3 && !tp3Hit) {
      signal = "多头全部止盈";
      clr = CloseBuyColor;
      tp1Hit = tp2Hit = tp3Hit = true;
      lastSignal = 0;
      return signal;
   }
   
   if(price >= tp2 && !tp2Hit) {
      signal = "多头第二层止盈";
      clr = CloseBuyColor;
      tp2Hit = true;
      currentTakeProfit = tp3;
      return signal;
   }
   
   if(price >= tp1 && !tp1Hit) {
      signal = "多头第一层止盈";
      clr = CloseBuyColor;
      tp1Hit = true;
      currentTakeProfit = tp2;
      return signal;
   }
   
   return "";
}

//+------------------------------------------------------------------+
//| 计算分层止盈（空头）                                             |
//+------------------------------------------------------------------+
string CheckLayeredTakeProfitShort(double price, double atr, double atrMultiplier)
{
   if(lastSignal != -1 || !UseLayeredTP) return "";
   
   double tp1 = entryPrice - atr * atrMultiplier * (TP1Percent / 100.0);
   double tp2 = entryPrice - atr * atrMultiplier * (TP2Percent / 100.0);
   double tp3 = entryPrice - atr * atrMultiplier * (TP3Percent / 100.0);
   
   string signal = "";
   color clr = SellColor;
   
   // 检查三层止盈
   if(price <= tp3 && !tp3Hit) {
      signal = "空头全部止盈";
      clr = CloseSellColor;
      tp1Hit = tp2Hit = tp3Hit = true;
      lastSignal = 0;
      return signal;
   }
   
   if(price <= tp2 && !tp2Hit) {
      signal = "空头第二层止盈";
      clr = CloseSellColor;
      tp2Hit = true;
      currentTakeProfit = tp3;
      return signal;
   }
   
   if(price <= tp1 && !tp1Hit) {
      signal = "空头第一层止盈";
      clr = CloseSellColor;
      tp1Hit = true;
      currentTakeProfit = tp2;
      return signal;
   }
   
   return "";
}

//+------------------------------------------------------------------+
//| 检查追踪止损是否触发                                             |
//+------------------------------------------------------------------+
string CheckTrailingStopHit(double price)
{
   if(lastSignal == 1 && price <= currentTrailingStop) {
      return "多头追踪止损";
   }
   if(lastSignal == -1 && price >= currentTrailingStop) {
      return "空头追踪止损";
   }
   return "";
}

//+------------------------------------------------------------------+
//| 绘制信号文字                                                    |
//+------------------------------------------------------------------+
void DrawSignalText(string signal, color clr, datetime t, double price)
{
   if(!ShowSignalText) return;
   
   ObjectsDeleteAll(0, objPrefix);
   string objName = objPrefix + "Signal_" + TimeToString(t);
   
   if(ObjectCreate(0, objName, OBJ_TEXT, 0, t, price)) {
      ObjectSetString(0, objName, OBJPROP_TEXT, signal);
      ObjectSetInteger(0, objName, OBJPROP_FONTSIZE, FontSize);
      ObjectSetInteger(0, objName, OBJPROP_COLOR, clr);
      ObjectSetInteger(0, objName, OBJPROP_ANCHOR, ANCHOR_CENTER);
      ObjectSetString(0, objName, OBJPROP_FONT, "Arial Bold");
      ObjectSetInteger(0, objName, OBJPROP_BACK, false);
      ObjectSetInteger(0, objName, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, objName, OBJPROP_HIDDEN, false);
   }
}

//+------------------------------------------------------------------+
//| 更新状态标签                                                    |
//+------------------------------------------------------------------+
void UpdateStatusLabel(string signal, color clr, datetime t)
{
   ObjectSetString(0, labelName, OBJPROP_TEXT, signal + "\n" + TimeToString(t) + 
                   "\nEntry: " + DoubleToString(entryPrice, _Digits) +
                   "\nStop: " + DoubleToString(currentTrailingStop, _Digits) +
                   "\nTP: " + DoubleToString(currentTakeProfit, _Digits));
   ObjectSetInteger(0, labelName, OBJPROP_COLOR, clr);
}

//+------------------------------------------------------------------+
//| 主计算                                                           |
//+------------------------------------------------------------------+
int OnCalculate(const int rates_total,
                const int prev_calculated,
                const datetime &time[],
                const double &open[],
                const double &high[],
                const double &low[],
                const double &close[],
                const long &tick_volume[],
                const long &volume[],
                const int &spread[])
{
   if(rates_total < JMAPeriod + 10) return(rates_total);
   
   int start = (prev_calculated > 0) ? prev_calculated - 1 : 0;
   if(start < 0) start = 0;
   int count = rates_total - start;
   if(count <= 0) return(rates_total);
   
   // 复制MA值
   double maArray[];
   ArraySetAsSeries(maArray, true);
   if(CopyBuffer(maHandle, 0, 0, rates_total, maArray) < rates_total) return(rates_total);
   
   // 复制ATR值
   double atrArray[];
   ArraySetAsSeries(atrArray, true);
   if(CopyBuffer(atrHandle, 0, 0, rates_total, atrArray) < rates_total) return(rates_total);
   
   // 计算轨道
   for(int i = start; i < rates_total; i++) {
      MiddleBuffer[i] = maArray[i];
      double atr = atrArray[i];
      if(atr > 0) {
         UpperBuffer[i] = MiddleBuffer[i] + atr * KCMultiplier;
         LowerBuffer[i] = MiddleBuffer[i] - atr * KCMultiplier;
         FillBuffer[i] = UpperBuffer[i];
      } else {
         UpperBuffer[i] = MiddleBuffer[i];
         LowerBuffer[i] = MiddleBuffer[i];
         FillBuffer[i] = MiddleBuffer[i];
      }
      
      // 绘制追踪止损和止盈线
      if(lastSignal == 1) {
         TrailingStopBuffer[i] = currentTrailingStop;
         TakeProfitBuffer[i] = currentTakeProfit;
      } else if(lastSignal == -1) {
         TrailingStopBuffer[i] = currentTrailingStop;
         TakeProfitBuffer[i] = currentTakeProfit;
      }
   }
   
   // 最新K线处理
   int i = rates_total - 1;
   double mid = MiddleBuffer[i];
   double upper = UpperBuffer[i];
   double lower = LowerBuffer[i];
   double price = close[i];
   double atr = atrArray[i];
   datetime t = time[i];
   double atrMultiplier = KCMultiplier;
   
   if(mid <= 0 || upper <= 0 || lower <= 0 || atr <= 0) return(rates_total);
   
   string signal = "";
   color clr = clrWhite;
   int newSignal = lastSignal;
   
   // ===== 1. 检查追踪止损是否触发 =====
   string stopSignal = CheckTrailingStopHit(price);
   if(stopSignal != "") {
      signal = stopSignal;
      clr = (lastSignal == 1) ? CloseBuyColor : CloseSellColor;
      newSignal = 0;
      tp1Hit = tp2Hit = tp3Hit = false;
   }
   // ===== 2. 检查分层止盈 =====
   else if(lastSignal == 1) {
      string tpSignal = CheckLayeredTakeProfitLong(price, atr, atrMultiplier);
      if(tpSignal != "") {
         signal = tpSignal;
         clr = CloseBuyColor;
         if(tpSignal == "多头全部止盈") {
            newSignal = 0;
            tp1Hit = tp2Hit = tp3Hit = false;
         }
      } else {
         UpdateTrailingStopLong(price, atr, atrMultiplier);
      }
   }
   else if(lastSignal == -1) {
      string tpSignal = CheckLayeredTakeProfitShort(price, atr, atrMultiplier);
      if(tpSignal != "") {
         signal = tpSignal;
         clr = CloseSellColor;
         if(tpSignal == "空头全部止盈") {
            newSignal = 0;
            tp1Hit = tp2Hit = tp3Hit = false;
         }
      } else {
         UpdateTrailingStopShort(price, atr, atrMultiplier);
      }
   }
   // ===== 3. 原始入场信号 =====
   else if(price > upper && t != lastSignalTime) {
      signal = "多";
      clr = BuyColor;
      newSignal = 1;
      entryPrice = price;
      highestPrice = price;
      currentTrailingStop = entryPrice - atr * atrMultiplier;
      currentTakeProfit = entryPrice + atr * atrMultiplier * (TP1Percent / 100.0);
      tp1Hit = tp2Hit = tp3Hit = false;
   }
   else if(price < lower && t != lastSignalTime) {
      signal = "空";
      clr = SellColor;
      newSignal = -1;
      entryPrice = price;
      lowestPrice = price;
      currentTrailingStop = entryPrice + atr * atrMultiplier;
      currentTakeProfit = entryPrice - atr * atrMultiplier * (TP1Percent / 100.0);
      tp1Hit = tp2Hit = tp3Hit = false;
   }
   
   // 执行信号
   if(signal != "" && t != lastSignalTime) {
      UpdateStatusLabel(signal, clr, t);
      DrawSignalText(signal, clr, t, price);
      lastSignal = newSignal;
      lastSignalTime = t;
      ChartRedraw(0);
   }
   
   return(rates_total);
}
//+------------------------------------------------------------------+
