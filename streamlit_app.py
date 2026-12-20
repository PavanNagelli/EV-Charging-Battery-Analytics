import streamlit as st

st.set_page_config(page_title="EV Charging Analytics", page_icon=":material/ev_station:", layout="wide")

pages = st.navigation(
    [
        st.Page("app_pages/overview.py", title="Executive Overview", icon=":material/dashboard:", default=True),
        st.Page("app_pages/stations.py", title="Stations & Demand", icon=":material/ev_station:"),
        st.Page("app_pages/battery.py", title="Battery Health", icon=":material/battery_charging_full:"),
        st.Page("app_pages/energy.py", title="Energy & Grid", icon=":material/bolt:"),
        st.Page("app_pages/customers.py", title="Customers", icon=":material/groups:"),
        st.Page("app_pages/pipeline.py", title="Pipeline Health", icon=":material/monitor_heart:"),
    ],
    position="top",
)

st.title(f"EV Charging Analytics · {pages.title}")
pages.run()
